# A plan has no calendar entry, RSVP surface, reminder or notifications.
class EventDraft < ApplicationRecord
  belongs_to :user
  belongs_to :society

  scope :for_deck, ->(deck) { where("plan -> 'event' ->> 'presentation_id' = ?", deck.id.to_s) }

  def self.start!(user:, society:, deck:, first:)
    create!(user: user, society: society, plan: {
      first_tasting: first,
      event: { title: deck&.title || "Our first tasting", presentation_id: deck&.id,
               pours_hidden_until_complete: deck&.guide&.mode == :blind },
      lineup: deck ? deck.presentation_bottles.linked.ordered.pluck(:bottle_id).uniq : []
    })
  end

  def first_tasting?
    plan["first_tasting"] == true
  end

  def build_event
    event = Event.new(plan.fetch("event").except("society_id"))
    event.assign_attributes(society: society, organizer: user)
    event
  end

  def lineup
    plan.fetch("lineup", [])
  end
end
