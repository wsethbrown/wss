# Alternate names on a bottle, added and removed by hand from the bottle's
# admin edit page. Aliases only widen what the matcher finds (see BottleAlias);
# they are never shown publicly.
class Admin::Bottles::AliasesController < Admin::BaseController
  # Removing an alias deletes a record: full admins only, like other deletes.
  before_action :require_delete_rights!, only: :destroy
  before_action :set_bottle

  def create
    bottle_alias = @bottle.aliases.new(name: params.dig(:bottle_alias, :name), source: "admin", created_by: current_user)
    if bottle_alias.save
      Rails.logger.info "Bottle alias recorded: alias #{bottle_alias.id} on bottle #{@bottle.id} by admin user #{current_user.id} (source admin)"
      redirect_to edit_admin_bottle_path(@bottle), notice: "Alternate name added."
    else
      Rails.logger.warn "Bottle alias refused for bottle #{@bottle.id} (admin user #{current_user.id}): #{bottle_alias.errors.full_messages.to_sentence}"
      redirect_to edit_admin_bottle_path(@bottle), alert: "That name was not added: #{bottle_alias.errors.full_messages.to_sentence}."
    end
  end

  def destroy
    bottle_alias = @bottle.aliases.find(params[:id])
    bottle_alias.destroy!
    Rails.logger.info "Bottle alias removed: alias #{bottle_alias.id} from bottle #{@bottle.id} by admin user #{current_user.id}"
    redirect_to edit_admin_bottle_path(@bottle), notice: "Alternate name removed."
  end

  private

  # Scoped through the URL's bottle, so an alias addressed under another
  # bottle's URL is a 404.
  def set_bottle
    @bottle = Bottle.find_by!(slug: params[:bottle_id])
  end
end
