# Les nouvelles du mois par e-mail (Michael, 2026-10-20) — un e-mail par membre
# du hub, chacun dans son propre job : un envoi qui échoue se rejoue seul, sans
# réécrire aux autres. Une nouvelle mise à la corbeille avant le départ ne part
# plus.
class NouvelleDuMoisEnvoiJob < ApplicationJob
  queue_as :default

  # `NouvellesDuMois.envoyer!` s'appelle dans la transaction qui publie ou catégorise le
  # message : sans ceci, un worker pouvait prendre le job AVANT le commit, ne pas trouver la
  # nouvelle (`nouvelle?` faux) et rendre sans rien envoyer, le verrou `members_emailed_at`
  # étant déjà posé : la nouvelle du mois ne partait jamais.
  self.enqueue_after_transaction_commit = true

  def perform(recording_id)
    recording = Recording.find_by(id: recording_id)
    return unless MySemisto::NouvellesDuMois.nouvelle?(recording)

    MySemisto::NouvellesDuMois.destinataires(recording.bucket.hub).find_each do |member|
      MembershipMailer.nouvelle_du_mois(recording, member).deliver_later
    end
  end
end
