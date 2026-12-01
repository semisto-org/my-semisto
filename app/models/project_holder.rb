# 7b.4-V1.x T4 (ISC-518, D8) — le porteur d'un projet design : un Contact du CRM
# rattaché au projet. Ce n'est PAS un compte client (invariant : pas de clients
# dans Terranova) — c'est le lien qui permet à un Member de retrouver SON projet
# dans My Semisto, quand son contact lui est rattaché.
class ProjectHolder < ApplicationRecord
  belongs_to :project
  belongs_to :contact

  validates :contact_id, uniqueness: { scope: :project_id }
  validate :project_is_a_design
  validate :contact_in_same_hub

  scope :primary_first, -> { order(primary: :desc, position: :asc, id: :asc) }

  # Le Member derrière le contact — nil tant que le CRM ne les a pas rapprochés.
  def member = contact&.member

  # #1179 (ISC-1121) — LA FRAÎCHEUR MY SEMISTO, EN TROIS ÉTATS ET TROIS SEULEMENT.
  #
  # La question que le designer se pose devant une carte de porteur n'est pas
  # « a-t-il un compte » mais « se sert-il de sa page ». Trois réponses, qui ne
  # se confondent jamais et dont aucune n'invente une date :
  #   :no_account  — pas de Member derrière le contact, il n'y a rien à visiter ;
  #   :never_seen  — le compte existe, personne n'est jamais venu ;
  #   :seen        — quelqu'un est venu, et on dit QUAND.
  # Au modèle et non dans l'ERB : la vue ne doit pas avoir à composer un état à
  # partir de deux `nil?` imbriqués, et l'état se teste sans navigateur.
  def portal_freshness
    return :no_account if member.nil?

    member.last_seen_at.nil? ? :never_seen : :seen
  end

  # La date de la dernière visite, ou nil. `to_date` : l'écran dit un jour, pas
  # une heure — « vu ici le 3 septembre 2026 » se lit, « il y a 4 h 12 » ment dès
  # qu'on recharge la page.
  def portal_last_seen_on = member&.last_seen_at&.to_date

  # …et le rapprochement À LA DEMANDE (vague devis). Un `Member` est une IDENTITÉ
  # par courriel, rien de plus : le créer n'adhère personne à l'association —
  # c'est `MemberEnrollment` qui fait l'adhésion. Sans ce rapprochement, un
  # porteur tout neuf recevait son devis SANS lien vers sa page, et la seconde
  # porte du portail (qui se résout par `contacts.member_id`) ne s'ouvrait pas.
  # Idempotent, et sans effet si le contact n'a pas de courriel.
  def ensure_member!
    return nil if contact&.email.blank?
    return contact.member if contact.member_id.present?

    member = Member.for_email!(contact.email, name: contact.display_name)
    contact.update!(member: member)
    member
  end

  private

  def project_is_a_design
    errors.add(:project, :invalid) unless project&.kind == "design"
  end

  # Un porteur vient du CRM de SON hub : un contact d'un autre hub n'a rien à
  # faire sur ce projet (l'isolation inter-hubs ne souffre pas d'exception).
  def contact_in_same_hub
    return if contact.nil? || project.nil?
    errors.add(:contact, :invalid) unless contact.hub_id == project.hub_id
  end
end
