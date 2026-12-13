# Another name a bottle is known by: what a member typed before picking the
# existing bottle ("member"), the name of a bottle merged into this one
# ("merge"), or one an admin added by hand ("admin"). Aliases are never shown
# publicly; they only widen what Bottle.match finds.
class BottleAlias < ApplicationRecord
  SOURCES = %w[member merge admin].freeze

  belongs_to :bottle
  belongs_to :created_by, class_name: "User", optional: true

  before_validation :set_normalized

  validates :name, presence: true, length: { maximum: 200 }
  validates :normalized, presence: { message: "has no identifying words" },
                         uniqueness: { scope: :bottle_id, message: "is already an alternate name of this bottle" }
  validates :source, inclusion: { in: SOURCES }

  private

  def set_normalized
    self.name = name.to_s.squish
    self.normalized = Bottles::NameKey.key(name)
  end
end
