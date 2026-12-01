# LA CLÔTURE DU BILAN D'UNE ACTIVITÉ (2026-10-07).
#
# Après la formation, une fois la liste des dépenses validée (salle,
# formateurs…), on clôture : le bénéfice net est FIGÉ, et son partage entre le
# pot commun et le pot du pôle avec lui. C'est un instantané, pas un calcul —
# une dépense saisie après coup ne déplace pas un euro déjà compté dans un pot ;
# l'écran montre l'écart, et un admin rouvre pour recompter.
#
# Les pots se lisent comme la SOMME des clôtures (`ContributionPots`) : on ne
# stocke aucun solde, il ne peut donc pas dériver de ce qui l'a produit.
class ContributionClosing < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :project
  belongs_to :pole
  belongs_to :contribution_rule, optional: true
  # Semisto Experience (étape 7) — une session Experience se clôture sur SA
  # répartition : part du formateur, pot du pôle, pot d'un projet.
  belongs_to :experience_share_rule, optional: true
  belongs_to :pot_project, class_name: "Project", optional: true
  belongs_to :closed_by, class_name: "User"

  validates :project_id, uniqueness: true
  validates :rate_percent, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
  validates :net_cents, :common_pot_cents, :pole_pot_cents, :project_pot_cents, :trainer_cents,
            numericality: { only_integer: true }
  validate :une_regle
  validates :closed_at, presence: true
  validate :tout_du_meme_hub

  def experience? = experience_share_rule_id.present?

  private

  def une_regle
    errors.add(:contribution_rule, :blank) if contribution_rule_id.nil? && experience_share_rule_id.nil?
  end

  def tout_du_meme_hub
    errors.add(:project_id, :invalid) if project && project.hub_id != hub_id
    errors.add(:pole_id, :invalid) if pole && pole.hub_id != hub_id
  end
end
