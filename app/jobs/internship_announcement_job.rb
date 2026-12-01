# 2026-10-27 — Nova prévient #pole-bureau qu'une personne vient de se rendre
# disponible pour un stage (InternshipAnnouncement).
class InternshipAnnouncementJob < ApplicationJob
  queue_as :default

  def perform(member)
    InternshipAnnouncement.deliver!(member)
  end
end
