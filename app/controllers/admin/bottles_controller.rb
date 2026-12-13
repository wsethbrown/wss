# app/controllers/admin/bottles_controller.rb
# Pin/unpin the label image, full-field edit, duplicates and merging. Delete
# flows live in Bottles::ReviewsController. Ghost-edit proposal review lives
# on #show. Alternate names: Bottles::AliasesController.
class Admin::BottlesController < Admin::BaseController
  # How many possible duplicates a bottle's page lists.
  POSSIBLE_DUPLICATES = 5
  # How many names from the reference list a bottle's page shows.
  OFFICIAL_NAMES = 3

  # A merge deletes the merged bottle, so it is a hard delete: full admins only.
  before_action :require_delete_rights!, only: [ :confirm_merge, :merge ]
  before_action :set_bottle, except: [ :index, :duplicates ]
  before_action :set_other_bottle, only: [ :confirm_merge, :merge ]

  def index
    @photo_count = BottlePhoto.pending.count
    @unchecked = Bottle.unchecked.count
    bottles = case params[:queue]
    when "unchecked" then Bottle.unchecked
    when "submissions" then Bottle.where(id: BottlePhoto.pending.select(:bottle_id))
    when "photos" then Bottle.where.missing(:pinned_label_image_attachment)
    else Bottle.all
    end
    @bottles = bottles.with_attached_pinned_label_image.with_attached_label_image.order(:name, :id).page(params[:page]).per(40)
    @review_counts = review_counts(@bottles)
  end

  def check_catalog
    @bottle.with_lock do
      if params[:version] != @bottle.updated_at.iso8601(6)
        return redirect_to admin_bottle_path(@bottle), alert: "The bottle changed. Check the latest details first."
      end

      @bottle.update!(catalog_checked_by: current_user, catalog_checked_at: Time.current)
    end
    Rails.logger.info "Catalog bottle #{@bottle.id} checked by admin #{current_user.id}"
    redirect_to admin_bottles_path(queue: "unchecked"), notice: "#{@bottle.name} checked."
  end

  def show
    @reviews = @bottle.reviews.includes(:user, images_attachments: :blob).order(created_at: :desc)
    @pending_edits = @bottle.bottle_edits.pending.includes(:user).group_by(&:field)
    @aliases = @bottle.aliases.order(:name)
    @possible_duplicates = Bottle.match(@bottle.name, distillery: @bottle.distillery,
                                        limit: POSSIBLE_DUPLICATES, except: @bottle)
    @possible_duplicates.reject! { |match| @bottle.abv && match.bottle.abv && @bottle.abv != match.bottle.abv }
    @review_counts = review_counts(@possible_duplicates.map(&:bottle))
    # Read-only help for tidying the name: how the trade lists write it.
    @official_names = ReferenceBottle.suggest(@bottle.name, limit: OFFICIAL_NAMES, search: false)
  end

  # Likely duplicate pairs across the whole catalog, closest first.
  def duplicates
    @pairs = Bottles::DuplicatePairs.call
    @review_counts = review_counts(@pairs.flat_map { |pair| [ pair.first, pair.second ] })
  end

  # What merging @other into @bottle would move. Changes nothing.
  def confirm_merge
    @preview = Bottles::Merge.new(keep: @bottle, merge: @other, admin: current_user).preview
  end

  def merge
    result = Bottles::Merge.new(keep: @bottle, merge: @other, admin: current_user).call
    if result.success?
      redirect_to admin_bottle_path(@bottle), notice: "#{@other.name} was merged into #{@bottle.name}."
    else
      redirect_to admin_bottle_path(@bottle), alert: "The merge did not happen: #{result.error}"
    end
  end

  def edit
    @aliases = @bottle.aliases.order(:name)
  end

  def update
    if @bottle.update(bottle_edit_params)
      redirect_to admin_bottle_path(@bottle), notice: "Bottle updated."
    else
      @aliases = @bottle.aliases.order(:name)
      render :edit, status: :unprocessable_entity
    end
  end

  def pin_image
    if params.dig(:bottle, :pinned_label_image).blank?
      redirect_to admin_bottle_path(@bottle), alert: "Choose an image to pin."
    else
      if @bottle.update(bottle_params)
        redirect_to admin_bottle_path(@bottle), notice: "Label image pinned."
      else
        redirect_to admin_bottle_path(@bottle), alert: @bottle.errors.full_messages.to_sentence
      end
    end
  end

  def unpin_image
    @bottle.pinned_label_image.purge_later
    redirect_to admin_bottle_path(@bottle), notice: "Pin removed. The derived image (or placeholder) shows again."
  end

  private

  def set_bottle
    @bottle = Bottle.find_by!(slug: params[:id])
  end

  # Review counts for a list of bottles, in one query.
  def review_counts(bottles)
    counts = Review.where(bottle_id: bottles.map(&:id)).group(:bottle_id).count
    counts.default = 0
    counts
  end

  # The bottle to merge away, named by ?other=<slug>. A missing, unknown or
  # identical bottle goes back to the bottle's page with the reason.
  def set_other_bottle
    @other = Bottle.find_by(slug: params[:other].to_s)
    return if @other && @other != @bottle

    Rails.logger.warn "Bottle merge refused (admin user #{current_user.id}, bottle #{@bottle.id}): " \
                      "#{@other ? 'the other bottle is the same bottle' : 'the other bottle was not found'}"
    redirect_to admin_bottle_path(@bottle), alert: "Choose another bottle to merge into this one."
  end

  def bottle_params
    params.require(:bottle).permit(:pinned_label_image)
  end

  # Same five fields the ghost-edit whitelist uses (Task 2), slug and
  # created_by_id are deliberately never permitted here.
  def bottle_edit_params
    params.require(:bottle).permit(:name, :distillery, :region, :style, :abv)
  end
end
