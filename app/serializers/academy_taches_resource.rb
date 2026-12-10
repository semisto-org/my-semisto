# v2 : l'onglet « Tâches » de l'Academy (`GET /api/v1/my/academy/tasks`).
# Chaque projet porte la matière de l'onglet Tâches d'un projet v2
# (`TachesDuProjet#as_json`), précédée de ce que l'en-tête de son bloc montre en
# v1 : pastille du type, dates de la session, « Ouvrir la session / le projet ».
class AcademyTachesResource
  include Alba::Resource

  root_key :academy_tasks

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:filtre) { |h| { miennes: h[:miennes], session_id: h[:choisi]&.id } }
  attribute(:sessions) { |h| h[:projets].map { |p| { id: p.id, nom: p.name } } }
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
      ouvrir: ouvrir(projet, racine, taches),
      **taches
    }
  end

  # Comme la v1 : une session mène à son onglet Tâches, le projet du pôle à son
  # outil Tâches (l'onglet v2 du projet).
  def self.ouvrir(projet, racine, taches)
    if racine
      { libelle: I18n.t("academio.tasks.open_session"), url: Academio::LiensReact.session(racine.id, "taches") }
    elsif taches[:todoset]
      { libelle: I18n.t("academio.tasks.open_project"), url: Academio::LiensReact.projet(projet.id, "taches") }
    end
  end
end
