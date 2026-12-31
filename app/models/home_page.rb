# Refonte, étape 4 (Michael, 2026-10-14) — l'accueil qui s'ouvre à la connexion
# et sur « /home ».
#
# 2026-10-27 (Michael) — il n'y a plus qu'une règle : qui travaille dans un hub
# arrive sur Projets (la racine), un membre sans rôle d'équipe sur l'accueil de
# My Semisto (`/my`). L'accueil travail et la préférence qui choisissait entre
# les deux sont partis ; la colonne `members.accueil` reste, plus lue.
module HomePage
  def self.membre?(user) = !!user&.member&.portal_reachable?
  def self.travail?(user) = !!user&.memberships&.exists?

  # "membre" ou "travail" — l'accueil qui s'ouvre pour cette personne.
  def self.by_default(user) = travail?(user) ? "travail" : "membre"
end
