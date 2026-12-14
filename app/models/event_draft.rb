# A plan has no calendar entry, RSVP surface, reminder or notifications.
class EventDraft < ApplicationRecord
  belongs_to :user
  belongs_to :society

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
