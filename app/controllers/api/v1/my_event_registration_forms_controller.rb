module Api
  module V1
    # v2 : l'éditeur du formulaire d'inscription publique d'un événement
    # (`/app/events/:id/registration-form`), jumeau de l'écran v1
    # `ScheduleEntries::RegistrationFormsController#edit` et `#update` :
    #   show : ce que lit l'éditeur (le formulaire, ou ses valeurs par défaut
    #          quand il n'existe pas encore, les types de champ, les réglages
    #          du téléphone et les textes d'exemple) ;
    #   update : enregistre le tout (crée le formulaire au besoin), les champs
    #            personnalisés REMPLACÉS par la liste envoyée, dans son ordre.
    #
    # Garde : l'événement s'ouvre dans le hub courant (X-Hub-Id), l'outil
    # Calendrier est allumé, et la personne écrit dans son projet ; sinon 404.
    # En prise d'identité, l'éditeur se lit mais rien ne s'enregistre (403).
    # Les textes riches passent par ActionText, rendus assainis.
    class MyEventRegistrationFormsController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :load_event
      before_action :refuse_impersonation!, only: :update

      LIBELLE_MAX = 200

      def show
        render json: { registration_form: screen(@entry.registration_form || @entry.build_registration_form(enabled: true)) }
      end

      def update
        form = @entry.registration_form || @entry.build_registration_form
        form.assign_attributes(attributs)
        if params.key?(:fields)
          liste = Array(params[:fields]).each_with_index.to_h do |f, i|
            f = f.respond_to?(:permit) ? f.permit(:id, :kind, :label, :help, :required, :options, options: []).to_h : {}
            f["options"] = Array(f["options"]).join("\n") if f.key?("options")
            [ i.to_s, f.merge("position" => i) ]
          end
          form.assign_fields(liste)
        end

        valide = form.valid?
        erreurs = erreurs_des_champs(form)
        if erreurs.any? || !valide
          return render_error("invalid", :unprocessable_content,
                              messages: form.errors.full_messages.presence || [ I18n.t("event_registration_forms.editor.fields_invalid") ],
                              fields: erreurs, form_fields: erreurs_du_formulaire(form))
        end

        form.save!
        render json: { registration_form: screen(form.reload), notice: I18n.t("flash.event_registration_forms.saved") }
      end

      private

      def attributs
        a = params.permit(:title, :description, :enabled, :phone_requirement, :submit_label,
                          :thank_you_title, :thank_you_message, :practical_info).to_h
        %w[title submit_label thank_you_title].each { |k| a[k] = a[k].to_s.squish.first(LIBELLE_MAX) if a.key?(k) }
        a["enabled"] = ActiveModel::Type::Boolean.new.cast(a["enabled"]) || false if a.key?("enabled")
        a
      end

      # Le refus PORTÉ par un bloc : sa position dans la liste envoyée, et
      # l'attribut en cause (`label` ou `options`), pour que l'éditeur le dise
      # sur le bon champ.
      def erreurs_des_champs(form)
        form.fields.each_with_index.flat_map do |f, i|
          e = []
          e << { index: i, attribute: "label", message: I18n.t("event_registration_forms.editor.label_missing") } if f["label"].blank?
          if EventRegistrationForm::CHOICE_KINDS.include?(f["kind"]) && f["options"].blank?
            e << { index: i, attribute: "options", message: I18n.t("event_registration_forms.editor.options_missing") }
          end
          e
        end
      end

      def erreurs_du_formulaire(form)
        form.errors.select { _1.attribute == :phone_requirement }.map { { attribute: "phone_requirement", message: _1.full_message } }
      end

      def load_event
        return if performed?

        @recording = openable_recordings.where(recordable_type: "ScheduleEntry").find(params[:id].to_s[/\A\d+\z/])
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(@recording.tool_kind)
        # Le formulaire et ses inscrit·es sont à qui ÉCRIT dans le projet ; un
        # simple lecteur (ISC-1071) reçoit 404.
        raise ActiveRecord::RecordNotFound unless @recording.bucket.writable_by?(Current.user)

        @entry = @recording.recordable
      end

      def html(rich) = ActionController::Base.helpers.sanitize(rich&.body&.to_html.to_s)

      def screen(form)
        {
          event: { id: @recording.id, title: @recording.title.to_s, url: schedule_entry_path(@recording),
                   hub_id: @recording.bucket&.hub_id, cancelled: @entry.cancelled? },
          persisted: form.persisted?,
          preview_url: form.persisted? ? public_event_registration_url(form.token) : nil,
          title: form.title.to_s,
          description_html: html(form.description),
          phone_requirement: form.phone_requirement,
          fields: form.fields.map do |f|
            { id: f["id"], kind: f["kind"], label: f["label"].to_s, help: f["help"].to_s,
              required: f["required"] ? true : false, options: Array(f["options"]) }
          end,
          submit_label: form.submit_label.to_s,
          thank_you_title: form.thank_you_title.to_s,
          thank_you_message_html: html(form.thank_you_message),
          practical_info_html: html(form.practical_info),
          enabled: form.enabled ? true : false,
          kinds: EventRegistrationForm::KINDS.map { { value: _1, label: I18n.t("event_registration_forms.kinds.#{_1}"), choice: EventRegistrationForm::CHOICE_KINDS.include?(_1) } },
          phone_requirements: EventRegistrationForm::PHONE_REQUIREMENTS.map { { value: _1, label: I18n.t("event_registration_forms.phone.#{_1}") } },
          max_fields: EventRegistrationForm::MAX_FIELDS,
          placeholders: {
            title: @recording.title.to_s,
            submit_label: I18n.t("public.event_registration.submit"),
            thank_you_title: I18n.t("public.event_registration.thanks.title"),
            thank_you_message: I18n.t("public.event_registration.thanks.body", event: @recording.title),
            description: I18n.t("event_registration_forms.editor.description_placeholder"),
            practical_info: I18n.t("event_registration_forms.editor.practical_info_placeholder")
          }
        }
      end

      def refuse_impersonation!
        return if performed? || Current.impersonation.blank?

        render_error("impersonation_refused", :forbidden, message: I18n.t("event_registration_forms.editor.impersonation_refused"))
      end
    end
  end
end
