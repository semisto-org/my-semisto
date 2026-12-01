module Api
  module V1
    # 2026-11-27 — les inscriptions d'un événement, par jeton : lire, pointer
    # une présence (`checked_in`), désinscrire (`cancelled: true`). S'inscrire
    # reste le geste public du formulaire ; rien ne s'efface, la trace reste.
    class EventRegistrationsController < BaseController
      before_action { require_scope!(:projecto) }

      def index
        regs = scope.includes(:form).order(:created_at, :id)
        regs = regs.where(event_registration_form_id: params[:form_id]) if params[:form_id].present?
        if params[:recording_id].present?
          entry = visible_recordings.where(recordable_type: "ScheduleEntry").find(params[:recording_id]).recordable
          regs = regs.where(event_registration_forms: { schedule_entry_id: entry.id })
        end
        regs = regs.active unless ActiveModel::Type::Boolean.new.cast(params[:include_cancelled])
        render json: { event_registrations: regs.map { reg_json(_1) } }
      end

      def show
        render json: { event_registration: reg_json(scope.find(params[:id])) }
      end

      def update
        reg = scope.find(params[:id])
        if params[:attendance].present?
          return render json: { error: "invalid attendance", code: "invalid_attendance" }, status: :unprocessable_entity unless EventRegistration::ATTENDANCES.include?(params[:attendance].to_s)

          reg.set_attendance!(params[:attendance])
        elsif params.key?(:checked_in)
          reg.set_attendance!(ActiveModel::Type::Boolean.new.cast(params[:checked_in]) ? "present" : "absent")
        end
        reg.cancel! if ActiveModel::Type::Boolean.new.cast(params[:cancelled])
        render json: { event_registration: reg_json(reg) }
      end

      private

      def scope
        EventRegistration.joins(form: { schedule_entry: :recording })
                         .where(recordings: { id: visible_recordings.where(recordable_type: "ScheduleEntry").select(:id) })
      end

      def reg_json(reg)
        { id: reg.id, form_id: reg.event_registration_form_id, first_name: reg.first_name, last_name: reg.last_name,
          email: reg.email, phone: reg.phone,
          answers: reg.form.fields.to_h { |f| [ f["label"], reg.answer_text(f) ] },
          raw_answers: reg.answers, registered_at: reg.created_at, cancelled_at: reg.cancelled_at,
          checked_in_at: reg.checked_in_at, excused_at: reg.excused_at, attendance: reg.attendance, confirmation_sent_at: reg.confirmation_sent_at,
          reminder_sent_at: reg.reminder_sent_at, thanked_at: reg.thanked_at }
      end
    end
  end
end
