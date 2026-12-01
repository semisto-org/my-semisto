class ApplicationMailbox < ActionMailbox::Base
  # Emails forwarded to a project's inbox address (inbox-<token>@…).
  routing(/inbox-[a-z0-9]+@/i => :forwards)
  # Semisto Experience — le relais formateur ↔ inscrit (experience-<token>@…).
  routing(/experience-[a-z0-9]+@/i => :experience_relay)
end
