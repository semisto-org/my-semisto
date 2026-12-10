# Les adresses des écrans React de l'Academy (`/app/academy/…`), pour les liens
# que l'API donne à l'écran. Un seul endroit, pour qu'aucun lien de l'Academy ne
# mène à une page v1 Hotwire (`/academio/…`, `/schedule_entries/…`, `/projects/…`).
# Les fichiers (CSV, blobs) restent des routes Rails : ils n'ont pas leur place ici.
module Academio
  module LiensReact
    BASE = "/app/academy".freeze
    PROJETS = "/app/projets".freeze
    EVENEMENTS = "/app/events".freeze
    ADMINISTRATIF = "/app/administratif".freeze

    def self.vers(chemin = "", **params)
      q = params.compact.to_query
      "#{BASE}#{chemin}#{q.empty? ? "" : "?#{q}"}"
    end

    # Le catalogue et les types d'activité.
    def self.types = vers("/types")
    def self.type_nouveau = vers("/types/new")
    def self.type(id) = vers("/types/#{id}")
    def self.type_workflow(id) = vers("/types/#{id}/workflow")
    def self.type_couts(id) = vers("/types/#{id}/couts")
    def self.type_sessions(id) = vers("/types/#{id}/sessions")
    def self.organiser(type_id = nil) = vers("/nouvelle", type: type_id)

    # Une session (l'outil « Formation » d'un projet) et ses écrans.
    def self.session(liste_id, ecran = nil) = vers("/sessions/#{liste_id}#{"/#{ecran}" if ecran}")
    def self.workflow_de_session(liste_id) = session(liste_id, "workflow")
    def self.seance_neuve(liste_id) = session(liste_id, "seances/new")
    def self.seance(liste_id, id) = session(liste_id, "seances/#{id}")

    # Les réglages et le carnet.
    def self.codes_promo = vers("/reglages/codes-promo")
    def self.code_promo_neuf = vers("/reglages/codes-promo/nouveau")
    def self.code_promo(id) = vers("/reglages/codes-promo/#{id}")
    def self.idees = vers("/idees")
    def self.idee_neuve = vers("/idees/nouvelle")
    def self.idee(id) = vers("/idees/#{id}")
    def self.contact_a_modifier(id) = vers("/contacts/#{id}/edit")

    # Un projet ordinaire (une activité sans outil « Formation » n'a pas d'écran de session).
    def self.projet(id, outil = nil) = "#{PROJETS}/#{id}#{"/#{outil}" if outil}"

    # L'écran d'une activité : sa session quand elle a un outil « Formation », son projet sinon.
    def self.session_ou_projet(activite)
      racine = activite.training_root
      racine ? session(racine.id) : projet(activite.id)
    end

    # Une séance est un événement du calendrier : sa page, et son composer complet
    # (récurrence, réunion, organisateurs, participants) sont ceux de l'agenda.
    def self.evenement(recording_id) = "#{EVENEMENTS}/#{recording_id}"
    def self.evenement_a_modifier(recording_id) = "#{EVENEMENTS}/#{recording_id}/edit"
    # La page v1 de la séance, que `?ancienne=1` garde servie : pour un texte d'hébergement ou de repas que l'éditeur
    # React ne garde pas (pièce jointe, image, tableau). Un seul saut, sans repasser par le composer React.
    def self.evenement_ancienne(recording_id) = Rails.application.routes.url_helpers.edit_schedule_entry_path(recording_id, ancienne: 1)
    def self.evenement_neuf(projet_id:, date: nil) = "#{EVENEMENTS}/new?#{{ target_project_id: projet_id, date: date }.compact.to_query}"

    # Une dépense à enregistrer : l'écran d'Administratif, dont le droit est vérifié par le serveur.
    def self.depense_neuve = Administratio::LiensReact.depense_neuve
    def self.depenses = "#{ADMINISTRATIF}/depenses"
  end
end
