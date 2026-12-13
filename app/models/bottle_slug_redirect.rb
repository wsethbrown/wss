# The slug of a bottle that was merged into another, so its old URL
# (/bottles/<old-slug>) still lands on the bottle that was kept.
class BottleSlugRedirect < ApplicationRecord
  belongs_to :bottle

  validates :slug, presence: true, uniqueness: true
end
