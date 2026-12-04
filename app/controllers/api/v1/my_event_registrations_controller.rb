module Api
  module V1
    # v2 : les inscriptions publiques d'un événement, côté équipe
    # (`EventRegistrationsScreen`), jumeau de l'écran v1
    # `ScheduleEntries::RegistrationsController` et de la bascule de
    # `ScheduleEntries::RegistrationFormsController` :
    #   show       — la liste, les compteurs, le lien public, les e-mails ;
    #   export     — le CSV (`EventRegistrationsCsv`), le même que la v1 ;
    #   attendance — pointer présent·e, excusé·e ou absent·e (valeur VOULUE) ;
    #   destroy    — désinscrire (`cancel!`, la trace reste) ;
    #   thank      — le remerciement aux présent·es et excusé·es, une fois ;
    #   open_form  — ouvrir les inscriptions (crée le formulaire au besoin) ;
    #   toggle     — fermer ou rouvrir le formulaire (`enabled`, valeur VOULUE).
    #
    # Même garde que la v1 : l'événement doit s'ouvrir dans le hub courant
    # (`openable_recordings`, X-Hub-Id), l'outil Calendrier allumé, ET la
    # personne doit écrire dans son projet (un lecteur seul : 404).
    # En prise d'identité, la page se lit mais aucun geste ne se fait au nom de
    # la personne (403 `impersonation_refused`). Le remerciement envoie des
    # e-mails : geste de l'écran seulement (403 `screen_only` pour un jeton),
    # 10 envois par heure et par personne.
    class MyEventRegistrationsController < BaseController
      GESTES = %i[attendance destroy thank open_form toggle].freeze

      before_action -> { require_scope!(:projecto) }
      before_action :load_event
      before_action :refuse_impersonation!, only: GESTES
      before_action :require_screen!, only: :thank
      before_action :load_form, except: %i[show open_form]
      rate_limit to: 10, within: 1.hour, only: :thank, store: MySemisto::CarpoolingParticipants::Cadence, name: "event-thanks",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests, message: I18n.t("event_registrations.thanks.too_many")) }

      SUBJECT_MAX = 200
      BODY_MAX = 5000

      def show
        render json: { event_registrations: screen }
      end

      def export
        send_data EventRegistrationsCsv.new(@form).to_s, type: "text/csv; charset=utf-8",
                  filename: "inscriptions-#{@recording.title.to_s.parameterize.presence || 'evenement'}.csv"
      end

      def attendance
        reg = @form.active_registrations.find(params[:registration_id])
        status = params[:status].to_s
        unless EventRegistration::ATTENDANCES.include?(status)
          return render_error("invalid_attendance", :unprocessable_content)
        end

        reg.set_attendance!(status)
        render json: { event_registrations: screen }
      end

      def destroy
        reg = @form.registrations.find(params[:registration_id])
        reg.cancel!
        render json: { event_registrations: screen, notice: I18n.t("flash.event_registrations.cancelled", name: reg.full_name) }
      end

      def thank
        subject = params[:subject].to_s.squish.first(SUBJECT_MAX)
        body = params[:body].to_s.strip.first(BODY_MAX)
        if subject.blank? || body.blank?
          return render_error("thanks_missing", :unprocessable_content, message: I18n.t("flash.event_registrations.thanks_missing"),
                              fields: { subject: subject.blank?, body: body.blank? })
        end

        cibles = @form.registrations.to_thank.to_a
        if cibles.empty?
          return render_error("nobody_to_thank", :unprocessable_content, message: I18n.t("flash.event_registrations.thanked", count: 0))
        end

        cibles.each { |reg| EventRegistrationMailer.thank_you(reg, subject: subject, body: body).deliver_later }
        render json: { event_registrations: screen, notice: I18n.t("flash.event_registrations.thanked", count: cibles.size) }
      end

      def open_form
        entry = @recording.recordable
        return render_error("event_cancelled", :unprocessable_content) if entry.registration_form.nil? && entry.cancelled?

        form = entry.registration_form || entry.create_registration_form!(enabled: true)
        form.update!(enabled: true) unless form.enabled?
        render json: { event_registrations: screen, notice: I18n.t("flash.event_registration_forms.opened") }
      end

      def toggle
        return render_error("param_missing", :bad_request, param: "enabled") unless params.key?(:enabled)

        voulu = ActiveModel::Type::Boolean.new.cast(params[:enabled]) || false
        @form.update!(enabled: voulu)
        render json: { event_registrations: screen,
                       notice: I18n.t(voulu ? "flash.event_registration_forms.opened" : "flash.event_registration_forms.closed") }
      end

      private

      def load_event
        return if performed?

        @recording = openable_recordings.where(recordable_type: "ScheduleEntry").find(params[:id].to_s[/\A\d+\z/])
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(@recording.tool_kind)
        # Les inscrit·es (e-mails, téléphones, réponses) et leurs gestes sont à
        # qui ÉCRIT dans le projet ; un simple lecteur (ISC-1071) reçoit 404.
        raise ActiveRecord::RecordNotFound unless @recording.bucket.writable_by?(Current.user)
      end

      def load_form
        return if performed?

        @form = @recording.recordable.registration_form or raise ActiveRecord::RecordNotFound
      end

      def screen
        EventRegistrationsScreen.new(@recording.reload, public_url: ->(token) { public_event_registration_url(token) },
                                                        impersonation: impersonation?).as_json
      end

      def refuse_impersonation!
        return if performed? || !impersonation?

        render_error("impersonation_refused", :forbidden, message: I18n.t("event_registrations.impersonation_refused"))
      end

      def impersonation? = Current.impersonation.present?
    end
  end
end
