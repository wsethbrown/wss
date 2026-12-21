# Merges one catalog bottle into another: an admin found two entries for the
# same product. Everything that points at the merged bottle moves to the kept
# one, the merged bottle's names become aliases, its address redirects, and it
# is deleted. One transaction: it all happens or none of it does.
#
#   merge = Bottles::Merge.new(keep: kept, merge: duplicate, admin: current_user)
#   merge.preview  # => counts of what would move; changes nothing
#   merge.call     # => Result (success?, counts, error)
#
# Rows that cannot move because the kept bottle already holds that place are
# dropped, and counted as *_dropped so the confirmation page can say so:
#   - both bottles on one event's pour list: the kept bottle's pour stays, and
#     that night's reviews of the merged bottle are re-pointed to it
#   - both on one deck's pour list, or on one member's shelf: the kept row stays
#   - the same member proposed the same field on both: the kept proposal stays
# Conflicting reviews block the entire merge. Neither rating can replace the other.
class Bottles::Merge
  Result = Struct.new(:success, :counts, :error, keyword_init: true) do
    def success? = success
  end

  FILLABLE = %i[distillery region style abv].freeze
  IMAGES = %i[pinned_label_image label_image].freeze

  def initialize(keep:, merge:, admin:)
    @keep = keep
    @merge = merge
    @admin = admin
  end

  # What #call would do, as counts. Read-only.
  def preview
    {
      reviews: movable_reviews.count,
      review_conflicts: colliding_reviews.count,
      event_pours: movable(EventBottle, :event_id).count,
      event_pours_dropped: colliding(EventBottle, :event_id).count,
      deck_pours: movable(PresentationBottle, :presentation_id).count,
      deck_pours_dropped: colliding(PresentationBottle, :presentation_id).count,
      shelf_items: movable(ShelfItem, :user_id).count,
      shelf_items_dropped: colliding(ShelfItem, :user_id).count,
      edits: @merge.bottle_edits.count - colliding_edits.count,
      edits_dropped: colliding_edits.count,
      aliases: new_alias_names.size,
      images: IMAGES.count { |image| carry_image?(image) },
      filled: FILLABLE.select { |field| @keep[field].blank? && @merge[field].present? }
    }
  end

  def call
    return refuse("a bottle cannot be merged into itself") if @keep.id == @merge.id

    counts = nil
    Bottle.transaction do
      [ @keep, @merge ].sort_by(&:id).each(&:lock!)
      # A pour ID is the guest's voting target until the host finishes.
      nights = Event.where(id: EventBottle.where(bottle_id: [ @keep.id, @merge.id ]).select(:event_id))
      if nights.order(:id).lock.to_a.any?(&:live?)
        return refuse("Finish the live tasting before merging these bottles.")
      end
      if @merge.bottle_photos.pending.where(user_id: @keep.bottle_photos.pending.select(:user_id)).exists?
        return refuse("Review the pending photos from the same member before merging these bottles.")
      end
      # An admin may have opened the confirmation before a new review arrived.
      # Check again under the bottle locks, before touching any related records.
      counts = preview
      if counts[:review_conflicts].positive?
        return refuse("A member reviewed both bottles in the same setting. Both reviews are unchanged.")
      end
      @merge.bottle_photos.update_all(bottle_id: @keep.id)
      EventDraft.where("plan -> 'lineup' @> ?::jsonb", [ @merge.id ].to_json).lock.find_each do |draft|
        ids = draft.lineup.map { |id| id == @merge.id ? @keep.id : id }.uniq
        draft.update!(plan: draft.plan.merge("lineup" => ids))
      end

      @merge.reviews.update_all(bottle_id: @keep.id)

      # delete_all on purpose: EventBottle refuses to destroy a pour that has
      # reviews, and those reviews now belong to the kept bottle's pour.
      colliding(EventBottle, :event_id).delete_all
      EventBottle.where(bottle_id: @merge.id).update_all(bottle_id: @keep.id)
      colliding(PresentationBottle, :presentation_id).delete_all
      PresentationBottle.where(bottle_id: @merge.id).update_all(bottle_id: @keep.id)
      colliding(ShelfItem, :user_id).delete_all
      ShelfItem.where(bottle_id: @merge.id).update_all(bottle_id: @keep.id)
      colliding_edits.delete_all
      @merge.bottle_edits.update_all(bottle_id: @keep.id)

      carry_names
      @merge.slug_redirects.update_all(bottle_id: @keep.id)
      BottleSlugRedirect.create!(slug: @merge.slug, bottle: @keep)
      IMAGES.each { |image| @merge.public_send(image).attachment.update!(record: @keep) if carry_image?(image) }
      FILLABLE.each { |field| @keep[field] = @merge[field] if @keep[field].blank? }
      @keep.save!

      # A fresh copy: the loaded one still remembers rows and images that have
      # moved, and destroying it would take them along.
      leftover = Bottle.find(@merge.id)
      raise ActiveRecord::RecordNotDestroyed, "bottle #{leftover.id} still has reviews" if leftover.reviews.exists?
      leftover.destroy!
    end

    Rails.logger.info "Bottle merge by admin user #{@admin.id}: kept bottle #{@keep.id}, merged bottle #{@merge.id}; " \
                      "#{counts.map { |name, n| "#{name} #{Array(n).join('/').presence || 'none'}" }.join(', ')}"
    Result.new(success: true, counts: counts)
  rescue ActiveRecord::ActiveRecordError => e
    Rails.logger.error "Bottle merge failed (admin user #{@admin.id}, keep #{@keep.id}, merge #{@merge.id}): " \
                       "#{e.class}: #{e.message}. Nothing was changed."
    Result.new(success: false, error: e.message)
  end

  private

  def refuse(reason)
    Rails.logger.warn "Bottle merge refused (admin user #{@admin.id}, keep #{@keep.id}, merge #{@merge.id}): #{reason}"
    Result.new(success: false, error: reason)
  end

  # Rows of `model` on the merged bottle whose `scope_column` (an event, a
  # deck, a member) already has a row for the kept bottle.
  def colliding(model, scope_column)
    model.where(bottle_id: @merge.id)
         .where(scope_column => model.where(bottle_id: @keep.id).select(scope_column))
  end

  def movable(model, scope_column)
    model.where(bottle_id: @merge.id).where.not(id: colliding(model, scope_column).select(:id))
  end

  # Same member, same setting (event_id, or both solo), a review on each bottle.
  def colliding_reviews
    @merge.reviews.where(<<~SQL.squish, keep: @keep.id)
      EXISTS (SELECT 1 FROM reviews kept
              WHERE kept.bottle_id = :keep AND kept.user_id = reviews.user_id
                AND kept.event_id IS NOT DISTINCT FROM reviews.event_id)
    SQL
  end

  def movable_reviews
    @merge.reviews.where.not(id: colliding_reviews.select(:id))
  end

  # A pending proposal by the same member on the same field of both bottles.
  def colliding_edits
    @merge.bottle_edits.pending.where(<<~SQL.squish, keep: @keep.id)
      EXISTS (SELECT 1 FROM bottle_edits kept
              WHERE kept.bottle_id = :keep AND kept.status = 'pending'
                AND kept.field = bottle_edits.field AND kept.user_id = bottle_edits.user_id)
    SQL
  end

  # The merged bottle's name and aliases that the kept bottle does not
  # already answer to, as [name, source, created_by_id].
  def new_alias_names
    known = @keep.aliases.pluck(:normalized).to_set << Bottles::NameKey.key(@keep.name)
    names = [ [ @merge.name, "merge", @admin.id ] ] + @merge.aliases.order(:id).pluck(:name, :source, :created_by_id)
    names.select { |name, _, _| key = Bottles::NameKey.key(name); key.present? && known.add?(key) }
  end

  def carry_names
    names = new_alias_names
    @merge.aliases.delete_all
    names.each { |name, source, created_by_id| @keep.aliases.create!(name: name, source: source, created_by_id: created_by_id) }
  end

  def carry_image?(image)
    @merge.public_send(image).attached? && !@keep.public_send(image).attached?
  end
end
