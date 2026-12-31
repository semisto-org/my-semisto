# Les adresses des écrans React de l'Academy (`/app/academy/…`), pour les liens
# que l'API donne à l'écran. Un seul endroit, pour qu'aucun lien de l'Academy ne
# mène à une page v1 Hotwire (`/academio/…`, `/schedule_entries/…`, `/projects/…`).
# Les fichiers (CSV, blobs) restent des routes Rails : ils n'ont pas leur place ici.
module Academio
  module ReactLinks
    BASE = "/app/academy".freeze
    PROJECTS = "/app/projects".freeze
    EVENTS = "/app/events".freeze
    ADMINISTRATION = "/app/administration".freeze

    def self.to(path = "", **params)
      q = params.compact.to_query
      "#{BASE}#{path}#{q.empty? ? "" : "?#{q}"}"
    end

    # Le catalogue et les types d'activité.
    def self.types = to("/types")
    def self.new_type = to("/types/new")
    def self.type(id) = to("/types/#{id}")
    def self.type_workflow(id) = to("/types/#{id}/workflow")
    def self.type_costs(id) = to("/types/#{id}/costs")
    def self.type_sessions(id) = to("/types/#{id}/sessions")
    def self.organize(type_id = nil) = to("/sessions/new", type: type_id)

    # Une session (l'outil « Formation » d'un projet) et ses écrans.
    def self.session(list_id, screen = nil) = to("/sessions/#{list_id}#{"/#{screen}" if screen}")
    def self.session_workflow(list_id) = session(list_id, "workflow")
    def self.new_class_session(list_id) = session(list_id, "classes/new")
    def self.class_session(list_id, id) = session(list_id, "classes/#{id}")

    # Les réglages et le carnet.
    def self.promo_codes = to("/settings/promo-codes")
    def self.new_promo_code = to("/settings/promo-codes/new")
    def self.promo_code(id) = to("/settings/promo-codes/#{id}")
    def self.ideas = to("/ideas")
    def self.new_idea = to("/ideas/new")
    def self.idea(id) = to("/ideas/#{id}")
    def self.contact_to_edit(id) = to("/contacts/#{id}/edit")

    # Un projet ordinaire (une activité sans outil « Formation » n'a pas d'écran de session).
    def self.project(id, tool = nil) = "#{PROJECTS}/#{id}#{"/#{tool}" if tool}"

    # L'écran d'une activité : la vue d'ensemble de sa session quand elle a un outil « Formation », son projet sinon.
    def self.session_or_project(activity)
      root = activity.training_root
      root ? session(root.id, "overview") : project(activity.id)
    end

    # Une séance est un événement du calendrier : sa page, et son composer complet
    # (récurrence, réunion, organisateurs, participants) sont ceux de l'agenda.
    def self.event(recording_id) = "#{EVENTS}/#{recording_id}"
    def self.event_to_edit(recording_id) = "#{EVENTS}/#{recording_id}/edit"
    def self.new_event(project_id:, date: nil) = "#{EVENTS}/new?#{{ target_project_id: project_id, date: date }.compact.to_query}"

    # Une dépense à enregistrer : l'écran d'Administratif, dont le droit est vérifié par le serveur.
    def self.new_expense = Administratio::ReactLinks.new_expense
    def self.expenses = "#{ADMINISTRATION}/expenses"
  end
end
