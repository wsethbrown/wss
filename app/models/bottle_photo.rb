class BottlePhoto < ApplicationRecord
  belongs_to :bottle
  belongs_to :user, optional: true
  belongs_to :reviewer, class_name: "User", optional: true
  has_one_attached :image
  scope :pending, -> { where(status: "pending") }

  validates :user, :consented_at, :submitted_name, presence: true, on: :create
  validates :status, inclusion: { in: %w[pending approved declined] }
  validates :image, presence: true, on: :create

  def decide!(decision, staff)
    raise ArgumentError unless staff.admin? && decision.in?(%w[approved declined])

    bottle.with_lock do
      lock!
      return false unless status == "pending"
      if decision == "approved"
        return false if bottle.pinned_label_image.attached?
        bottle.update!(pinned_label_image: image.blob)
        # The pin now owns the file. Unpinning it must still be able to purge it.
        image.detach
      end
      update!(status: decision, reviewer: staff, reviewed_at: Time.current)
    end
    image.purge_later if decision == "declined"
    true
  end
end
