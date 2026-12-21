module BottlesHelper
  def catalog_photo_url(bottle, large: false)
    if bottle.pinned_label_image.attached?
      variant = bottle.pinned_label_image.variant(resize_to_limit: large ? [ 1200, 1500 ] : [ 320, 400 ])
      rails_representation_path(variant, only_path: true)
    elsif (path = Bottles::Photographs.asset(bottle, large: large))
      image_path(path)
    end
  end
end
