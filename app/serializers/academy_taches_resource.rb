# v2 : l'onglet « Tâches » de l'Academy (`GET /api/v1/my/academy/tasks`).
# Chaque projet porte la matière de l'onglet Tâches d'un projet v2
# (`TachesDuProjet#as_json`), précédée de ce que l'en-tête de son bloc montre en
# v1 : pastille du type, dates de la session, « Ouvrir la session / le projet ».
class AcademyTachesResource
  include Alba::Resource

  root_key :academy_tasks

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:filtre) { |h| { miennes: h[:miennes], session_id: h[:choisi]&.id } }
  # Filtre « session » : à venir / en cours d'abord, puis les passées (date
  # décroissante). Le projet du pôle (sans dates) reste en tête du premier groupe.
  attribute(:sessions) { |h| self.class.sessions_du_filtre(h[:projets]) }
  # « Dans » : les projets où l'on peut poser une tâche.
  attribute(:destinations) do |h|
    h[:projets].select { |p| p.writable_by?(Current.user) }.map { |p| { id: p.id, nom: p.name } }
  end
  attribute(:personnes) { |h| h[:personnes].map { |u| { id: u.id, nom: u.full_name } } }
  attribute(:projets) { |h| h[:blocs].map { |projet, taches| self.class.bloc(projet, taches) } }

  def self.bloc(projet, taches)
    academy = projet.kind == "academy"
    racine = academy ? projet.training_root : nil
    {
      id: projet.id,
      nom: projet.name,
      couleur: projet.training_type&.color.presence,
      du: (projet.academy_first_day&.iso8601 if academy),
      au: (projet.academy_last_day&.iso8601 if academy),
      ouvrir: ouvrir(racine),
      **taches
    }
  end

  # Une session mène à son onglet Tâches. Le projet du pôle n'offre plus de lien
  # « Ouvrir le projet » (on y travaille déjà ici).
  def self.ouvrir(racine)
    return unless racine

    { libelle: I18n.t("academio.tasks.open_session"), url: Academio::LiensReact.session(racine.id, "taches") }
  end

  def self.sessions_du_filtre(projets)
    today = Date.current
    a_venir, passees = projets.partition { |p| !passee_pour_filtre?(p, today) }
    loin = Date.new(9999)
    # Pôle (hors academy) d'abord, puis sessions par premier jour.
    a_venir = a_venir.sort_by { |p| [ p.academy? ? 1 : 0, p.academy_first_day || loin, p.name ] }
    passees = passees.sort_by { |p| [ p.academy_last_day || p.academy_first_day || Date.new(1), p.name ] }.reverse
    a_venir.map { |p| ligne_session(p, "a_venir") } + passees.map { |p| ligne_session(p, "passees") }
  end

  def self.passee_pour_filtre?(projet, today)
    return false unless projet.academy?
    return true if projet.academy_cancelled? || projet.academy_status == "done"

    dernier = projet.academy_last_day
    dernier.present? && dernier < today
  end

  def self.ligne_session(projet, groupe)
    academy = projet.academy?
    {
      id: projet.id,
      nom: projet.name,
      du: (projet.academy_first_day&.iso8601 if academy),
      au: (projet.academy_last_day&.iso8601 if academy),
      groupe: groupe
    }
  end
end
