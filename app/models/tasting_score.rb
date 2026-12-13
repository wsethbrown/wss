# Unpublished scores. A blind tasting never sends a catalog ID to the guest.
class TastingScore < ApplicationRecord
  belongs_to :event_bottle
  belongs_to :user
  validates :rating, inclusion: { in: Review::VALID_RATINGS, message: "must be a half or whole star from ½ to 5" }
  validates :notes, length: { maximum: 5_000 }
end
