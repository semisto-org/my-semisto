module Api
  module V1
    # 2026-11-27 — le formulaire d'inscription PUBLIQUE d'un événement, par
    # jeton : le même que l'écran (« Ouvrir les inscriptions publiques », puis
    # l'éditeur). Borné aux événements que le porteur voit.
    class EventRegistrationFormsController < BaseController
      before_action { require_scope!(:projecto) }

      def index
        forms = scope.includes(schedule_entry: :recording)
        forms = forms.where(schedule_entries: { id: entry_for(params[:recording_id]).id }) if params[:recording_id].present?
        render json: { event_registration_forms: forms.order(:id).map { form_json(_1) } }
      end

      def show
        render json: { event_registration_form: form_json(scope.find(params[:id])) }
      end

      # Ouvre les inscriptions d'un événement (idempotent : le formulaire
      # existant est rendu, et rouvert s'il était fermé).
      def create
        entry = entry_for(params.require(:recording_id))
        existait = entry.registration_form.present?
        form = entry.registration_form || entry.create_registration_form!(enabled: true)
        form.update!(enabled: true) unless form.enabled?
        render json: { event_registration_form: form_json(form) }, status: existait ? :ok : :created
      end

      def update
        form = scope.find(params[:id])
        form.assign_attributes(params.permit(:title, :description, :enabled, :phone_requirement, :submit_label,
                                             :thank_you_title, :thank_you_message, :practical_info))
        if params.key?(:fields)
          liste = Array(params[:fields]).each_with_index.to_h { |f, i| [ i.to_s, f.permit!.to_h.merge("position" => i) ] }
          form.assign_fields(liste)
        end
        if form.save
          render json: { event_registration_form: form_json(form) }
        else
          render_error("invalid", :unprocessable_content, messages: form.errors.full_messages)
        end
      end

      private

      def scope
        EventRegistrationForm.joins(schedule_entry: :recording)
                             .where(recordings: { id: visible_recordings.where(recordable_type: "ScheduleEntry").select(:id) })
      end

      def entry_for(recording_id)
        visible_recordings.where(recordable_type: "ScheduleEntry").find(recording_id).recordable
      end

      def form_json(form)
        { id: form.id, recording_id: form.recording&.id, enabled: form.enabled, open: form.open?,
          closed_reason: form.closed_reason, public_url: public_event_registration_url(form.token),
          title: form.title, display_title: form.display_title, description: form.description.to_s,
          phone_requirement: form.phone_requirement, fields: form.fields, submit_label: form.submit_label,
          thank_you_title: form.thank_you_title, thank_you_message: form.thank_you_message.to_s,
          practical_info: form.practical_info.to_s, registrations_count: form.active_registrations.count,
          emails: form.emails_for_copy }
      end
    end
  end
end
