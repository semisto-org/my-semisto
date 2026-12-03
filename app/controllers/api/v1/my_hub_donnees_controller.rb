module Api
  module V1
    # v2 (C9) : Réglages du hub › Données, en React. Les jumeaux des écrans v1
    # `/hub_settings/exports`, `/hub_settings/trash` et
    # `/hub_settings/email_deliveries`.
    #
    #   GET  /my/hub/reglages/exports                       la liste (`HubDonneesVue#exports`)
    #   POST /my/hub/reglages/exports                       lancer un export (un seul à la fois)
    #   GET  /my/hub/reglages/exports/:id                   suivre un export
    #   POST /my/hub/reglages/exports/:id/telechargement    un lien signé de 5 minutes
    #   GET  /my/hub/reglages/exports/:id/archive?token=…   l'archive, par ce lien
    #   GET  /my/hub/reglages/corbeille                     projets et éléments jetés
    #   GET  /my/hub/reglages/emails                        le journal des e-mails
    #
    # Même garde que les autres Réglages : le scope `projecto` et les ADMINS du
    # hub courant (`HubSettings::BaseController`, 403 `forbidden` sinon). Un
    # export se cherche par `current_hub.hub_exports` : celui d'un autre hub est
    # un 404. Restaurer passe par les gestes déjà dans l'API
    # (`POST /hub_settings/trash/projects/:id/restore`, `POST /recordings/:id/restore`).
    #
    # L'ARCHIVE contient tout le travail du hub. Sa porte a deux verrous :
    #   1. la requête est authentifiée, par un admin du hub (la garde ci-dessus) ;
    #   2. elle porte un jeton signé qui nomme CET export et CETTE personne, et
    #      qui expire au bout de 5 minutes (`MessageVerifier`, `expires_in`).
    # Une adresse recopiée ailleurs ne sert donc ni à quelqu'un d'autre, ni plus
    # tard. L'export lui-même se ferme après `HubExport::RETENTION`. L'archive
    # est lue par le serveur et envoyée par morceaux : aucune redirection vers
    # un stockage, aucune adresse de fichier qui circulerait seule.
    #
    # Rien de personnel dans les journaux : le jeton s'appelle `token` (filtré
    # par `filter_parameters`), la recherche du journal `q` aussi (une adresse
    # e-mail), et l'erreur brute d'un export échoué ne sort pas de la base.
    class MyHubDonneesController < Api::V1::HubSettings::BaseController
      LIEN_TTL = 5.minutes

      before_action :set_export, only: %i[export telechargement archive]

      def exports
        render json: { hub_reglages_exports: vue.cadre.merge(vue.exports) }
      end

      # `HubSettings::ExportsController#create` : un seul export en vol à la fois.
      def lancer_export
        en_cours = current_hub.hub_exports.where(status: %w[pending running]).order(:created_at).first
        return render_error("already_running", :unprocessable_content, export: vue.export(en_cours)) if en_cours

        export = current_hub.hub_exports.create!(requester: Current.user)
        HubExportJob.perform_later(export.id)
        render json: { export: vue.export(export) }, status: :accepted
      end

      def export
        render json: { export: vue.export(@export) }
      end

      def telechargement
        return render_error("not_ready", :unprocessable_content) unless @export.downloadable?

        jeton = self.class.verificateur.generate({ "e" => @export.id, "u" => Current.user.id }, expires_in: LIEN_TTL, purpose: :archive)
        url = "#{request.base_url}/api/v1/my/hub/reglages/exports/#{@export.id}/archive?#{{ token: jeton }.to_query}"
        render json: { url: url, expire_dans: LIEN_TTL.to_i }, status: :created
      end

      def archive
        donnees = self.class.verificateur.verified(params[:token].to_s, purpose: :archive)
        unless donnees.is_a?(Hash) && donnees["e"] == @export.id && donnees["u"] == Current.user.id
          return render_error("link_invalid", :forbidden)
        end
        return render_error("expired", :gone) unless @export.downloadable?

        blob = @export.archive.blob
        response.headers["Content-Type"] = "application/zip"
        response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "attachment", filename: blob.filename.to_s)
        response.headers["Content-Length"] = blob.byte_size.to_s
        response.headers["Cache-Control"] = "private, no-store"
        response.headers["X-Content-Type-Options"] = "nosniff"
        self.response_body = Enumerator.new { |sortie| blob.download { |morceau| sortie << morceau } }
      end

      def corbeille
        render json: { hub_reglages_corbeille: vue.cadre.merge(vue.corbeille) }
      end

      def emails
        statut = params[:statut].presence_in(EmailDelivery::STATUSES)
        page = [ params[:page].to_i, 1 ].max
        render json: { hub_reglages_emails: vue.cadre.merge(vue.emails(q: params[:q].to_s.strip, statut: statut,
                                                                         connexion: params[:type] == "connexion", page: page)) }
      end

      def self.verificateur = Rails.application.message_verifier("hub_export_archive")

      private

      def vue = @vue ||= HubDonneesVue.new(hub: current_hub, lecteur: Current.user)

      def set_export
        @export = current_hub.hub_exports.find(params[:id])
      end
    end
  end
end
