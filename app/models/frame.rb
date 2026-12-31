# Refonte, étape 3 (Michael, 2026-10-16) — LE CADRE UNIQUE. Une seule barre
# latérale pour tout Terranova, groupée par rôle : l'espace membre (My Semisto),
# le travail d'équipe, l'Academy, la gestion. Elle remplace le sélecteur d'apps.
#
# Refonte, étape 8 (Michael, 2026-10-18 : « activer la nouvelle interface par
# défaut et la rendre utilisable sur mobile ») — LE CADRE EST LA NORME, pour
# toute personne connectée, sur grand écran comme sur téléphone (où la barre
# devient un tiroir, `frame/_drawer`).
#
# Michael, 2026-10-24 : « On peut maintenant désactiver l'ancienne interface ».
# La soupape des superadmins (préférence `nouvelle_interface`), le sélecteur
# d'apps et son raccourci ⇧I, les pastilles d'Administratif sont partis : le
# cadre s'allume pour toute personne connectée, sans exception. Une préférence
# `false` restée dans `User#view_preferences` n'est plus lue.
module Frame
  def self.active?(user) = user.present?

  # Refonte, étape 5 — TOUS LES ÉCRANS SONT DANS LE CADRE (2026-10-16). Sur
  # grand écran, ils perdent l'en-tête du haut : ses trois services
  # (Rechercher ⌘J, Notifications, Feedback) montent dans la barre latérale.
  # Sur téléphone, où la barre n'existe pas, rien ne change.
  #
  # Ils y sont entrés un par un, dans l'ordre du plan (Messagerie #1531,
  # Projets #1532, Agenda et Réunions #1533, Timesheets #1535, Academy #1537,
  # Finances #1539, Gestion #1540, Outils #1541) ; le reste (Activité,
  # Réglages du hub, rapports, profil, pings…) a suivi d'un bloc. Seuls les
  # outils GELÉS (étape 1, `Interface::FROZEN_SHELLS`) gardent leur en-tête :
  # ils ne sont plus dans la barre, et leur en-tête est le seul chemin qui en
  # ressort. Un nom couvre aussi ses sous-contrôleurs (`academio/activities`…).
  OUTSIDE_FRAME = Interface::FROZEN_SHELLS

  def self.screen_entry?(controller_path)
    path = controller_path.to_s
    OUTSIDE_FRAME.none? { |e| path == e || path.start_with?("#{e}/") }
  end
end
