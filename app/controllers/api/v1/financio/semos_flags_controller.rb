module Api
  module V1
    module Financio
      # API Semos (ISC-1610) — ce que le contrôle nocturne a retenu, et la
      # relecture du groupe de pilotage : mêmes gestes que Finances › Semos
      # (`::Financio::SemosFlagsController`). Valider crédite la ligne la nuit
      # suivante ; écarter demande un mot, que la personne reçoit par email.
      # Scope `financio`. Les refus ont la forme de toute l'API (v2, F5) :
      # `{ error: { code, message } }`, `note_required` (422) ou `already_reviewed` (409).
      class SemosFlagsController < BaseController
        before_action :load_flag, only: %i[clear reject]

        def index
          flags = SemosFlag.where(hub_id: current_hub.id).includes(:user, :reviewed_by, timesheet: { recording: :bucket })
          flags = flags.where(status: params[:status]) if params[:status].present?
          render json: { semos_flags: flags.order(created_at: :desc, id: :desc).limit(200).map { flag_json(_1) } }
        end

        def clear
          return conflict unless @flag.status.in?(%w[pending rejected])
          @flag.clear!(by: Current.user)
          @flag.notify_reviewed_later
          render json: { semos_flag: flag_json(@flag) }
        end

        def reject
          return conflict unless @flag.pending?
          if params[:note].to_s.squish.blank?
            return render_error("note_required", :unprocessable_content, message: I18n.t("semos.flags.errors.note_required").upcase_first)
          end
          @flag.reject!(by: Current.user, note: params[:note])
          @flag.notify_reviewed_later
          render json: { semos_flag: flag_json(@flag) }
        end

        private

        def load_flag
          @flag = SemosFlag.where(hub_id: current_hub.id).where.not(kind: "chain_broken").find(params[:id])
        end

        def conflict
          render_error("already_reviewed", :conflict, message: I18n.t("semos.flags.errors.not_pending").upcase_first)
        end

        def flag_json(flag)
          { id: flag.id, kind: flag.kind, status: flag.status, reason: flag.reason,
            user_id: flag.user_id, user: flag.user&.full_name, timesheet_id: flag.timesheet_id,
            worked_on: flag.worked_on, hours: flag.hours&.to_f, line: flag.line_label,
            review_note: flag.review_note, reviewed_by: flag.reviewed_by&.full_name, reviewed_at: flag.reviewed_at,
            created_at: flag.created_at }
        end
      end
    end
  end
end
