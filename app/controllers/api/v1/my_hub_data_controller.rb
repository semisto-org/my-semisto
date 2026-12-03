module Api
  module V1
    # v2 (C9) : Réglages du hub › Données, en React. Les jumeaux des écrans v1
    # `/hub_settings/exports`, `/hub_settings/trash` et
    # `/hub_settings/email_deliveries`.
    #
    #   GET  /my/hub/reglages/exports                       la liste (`HubDataView#exports`)
    #   POST /my/hub/reglages/exports                       lancer un export (un seul à la fois)
    #   GET  /my/hub/reglages/exports/:id                   suivre un export
    #   POST /my/hub/reglages/exports/:id/download_link     un lien signé de 5 minutes
    #   GET  /my/hub/reglages/exports/:id/archive?token=…   l'archive, par ce lien
    #   GET  /my/hub/reglages/trash                         projets et éléments jetés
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
    # tard. Lancer un export, demander le lien et lire l'archive se font depuis
    # l'ÉCRAN seulement (session) : un jeton Bearer, même d'admin, reçoit 403
    # `screen_only`. La liste et le suivi restent lisibles par l'API. L'export lui-même se ferme après `HubExport::RETENTION`. L'archive
    # est lue par le serveur et envoyée par morceaux : aucune redirection vers
    # un stockage, aucune adresse de fichier qui circulerait seule.
    #
    # Rien de personnel dans les journaux : le jeton s'appelle `token` (filtré
    # par `filter_parameters`), la recherche du journal `q` aussi (une adresse
    # e-mail), et l'erreur brute d'un export échoué ne sort pas de la base.
    class MyHubDataController < Api::V1::HubSettings::BaseController
      LINK_TTL = 5.minutes

      # Starting an export and pulling the archive stay on the screen: an admin
      # Bearer token must not be able to take the whole hub away.
      before_action :require_screen!, only: %i[start_export download_link archive]
      before_action :set_export, only: %i[show_export download_link archive]

      def exports
        render json: { hub_settings_exports: view.frame.merge(view.exports) }
      end

      # `HubSettings::ExportsController#create` : un seul export en vol à la fois.
      def start_export
        running = current_hub.hub_exports.where(status: %w[pending running]).order(:created_at).first
        return render_error("already_running", :unprocessable_content, export: view.export(running)) if running

        export = current_hub.hub_exports.create!(requester: Current.user)
        HubExportJob.perform_later(export.id)
        render json: { export: view.export(export) }, status: :accepted
      end

      def show_export
        render json: { export: view.export(@export) }
      end

      def download_link
        return render_error("not_ready", :unprocessable_content) unless @export.downloadable?

        token = self.class.verifier.generate({ "e" => @export.id, "u" => Current.user.id }, expires_in: LINK_TTL, purpose: :archive)
        url = "#{request.base_url}/api/v1/my/hub/reglages/exports/#{@export.id}/archive?#{{ token: token }.to_query}"
        render json: { url: url, expires_in: LINK_TTL.to_i }, status: :created
      end

      def archive
        payload = self.class.verifier.verified(params[:token].to_s, purpose: :archive)
        unless payload.is_a?(Hash) && payload["e"] == @export.id && payload["u"] == Current.user.id
          return render_error("link_invalid", :forbidden)
        end
        return render_error("expired", :gone) unless @export.downloadable?

        blob = @export.archive.blob
        response.headers["Content-Type"] = "application/zip"
        response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(disposition: "attachment", filename: blob.filename.to_s)
        response.headers["Content-Length"] = blob.byte_size.to_s
        response.headers["Cache-Control"] = "private, no-store"
        response.headers["X-Content-Type-Options"] = "nosniff"
        self.response_body = Enumerator.new { |out| blob.download { |chunk| out << chunk } }
      end

      def trash
        render json: { hub_settings_trash: view.frame.merge(view.trash) }
      end

      def emails
        status = params[:status].presence_in(EmailDelivery::STATUSES)
        page = [ params[:page].to_i, 1 ].max
        render json: { hub_settings_emails: view.frame.merge(view.emails(query: params[:q].to_s.strip, status: status,
                                                                           sign_in: params[:kind] == "sign_in", page: page)) }
      end

      def self.verifier = Rails.application.message_verifier("hub_export_archive")

      private

      def view = @view ||= HubDataView.new(hub: current_hub, reader: Current.user)

      def require_screen!
        render_error("screen_only", :forbidden) unless @current_api_token.is_a?(SessionApiToken)
      end

      def set_export
        @export = current_hub.hub_exports.find(params[:id])
      end
    end
  end
end
