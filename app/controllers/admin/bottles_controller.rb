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
    @bottles = Bottle.with_score.order(:name)
  end

  def show
    @reviews = @bottle.reviews.includes(:user, images_attachments: :blob).order(created_at: :desc)
    @pending_edits = @bottle.bottle_edits.pending.includes(:user).group_by(&:field)
    @aliases = @bottle.aliases.order(:name)
    @possible_duplicates = Bottle.match(@bottle.name, distillery: @bottle.distillery,
                                        limit: POSSIBLE_DUPLICATES, except: @bottle)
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
      @bottle.pinned_label_image.attach(bottle_params[:pinned_label_image])
      redirect_to admin_bottle_path(@bottle), notice: "Label image pinned."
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
