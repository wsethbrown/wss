class ProfilesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_user, only: [ :show ]

  def show
    # Membership in a PRIVATE society is not public record. Profiles show:
    # all of your own societies; for others, their public societies plus any
    # private ones you share with them (fellow members already know).
    @visible_societies =
      if @user == current_user
        @user.member_societies.includes(:creator)
      else
        @user.member_societies
             .where(is_private: false)
             .or(@user.member_societies.where(id: current_user.member_societies.select(:id)))
             .distinct.includes(:creator)
      end

    @tastings = @user.reviews.includes(:bottle, event: [ :society, :event_bottles, :presentation ]).recent_first.limit(20)

    # The shelf: one with_score query covers every linked bottle's community
    # rating; free-text entries have no bottle and no score.
    @shelf_items = @user.shelf_items.includes(:bottle).ordered.to_a
    shelf_bottle_ids = @shelf_items.filter_map(&:bottle_id)
    @shelf_scores = shelf_bottle_ids.any? ? Bottle.with_score.where(id: shelf_bottle_ids).index_by(&:id) : {}

    @favorites = @user == current_user ? current_user.favorites.includes(:favoritable).order(created_at: :desc).select { |f| f.favoritable.is_a?(User) || Pundit.policy(current_user, f.favoritable).show? } : []
  end

  private

  def set_user
    @user = User.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    redirect_to root_path, alert: "User not found"
  end
end
