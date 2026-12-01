# Le Playbook (2026-10-24) — une page arrivée à sa date de révision : ses
# auteurs reçoivent un rappel (une notification « reminder », donc aussi le
# courriel s'ils l'ont choisi), une seule fois par date.
class PlaybookRevisionJob < ApplicationJob
  queue_as :default

  def perform(today = Date.current)
    PlaybookPage.where(review_on: ..today).includes(:recording, :authors).find_each do |page|
      next unless page.review_due?(today) && page.recording&.status == "active"

      page.recording.notify!(kind: "reminder", actor: nil, recipients: page.authors.to_a)
      page.update_columns(review_reminded_on: today)
    end
  end
end
