# v2 : la sous-page « Retours de séance » d'une session Academy
# (`GET /api/v1/my/academy/sessions/:id/feedbacks`). Même lecture que l'écran v1
# `participant_lists/session_feedbacks#index` : les séances datées, dans l'ordre
# chronologique, chacune avec ses retours du plus récent au plus ancien.
class AcademySessionFeedbackResource
  class << self
    def call(page, scope:, reading:)
      activity = page.activity
      list = page.list
      class_sessions = class_sessions(activity, scope).to_a
      feedback = scope.active.where(recordable_type: "SessionFeedback", bucket_id: activity.id)
                     .includes(:recordable).order(created_at: :desc).to_a
                     .group_by { |rec| rec.recordable.schedule_entry_id }
      {
        academy_session_feedbacks: {
          id: list.id,
          header: { session: AcademySessionResource.session(page), tabs: AcademySessionResource.tabs(page, false),
                    settings: "/app/academy/sessions/#{list.id}/settings" },
          can_write: !reading && class_sessions.any?,
          notes: SessionFeedback::RATING_RANGE.map { |n| { value: n, label: I18n.t("training.feedbacks.rating_option", count: n) } },
          class_sessions: class_sessions.map do |rec|
            the_list = feedback[rec.recordable_id] || []
            { id: rec.id, label: label(rec), count_label: I18n.t("training.feedbacks.count", count: the_list.size),
              feedbacks: the_list.map { |r| return_to(r) } }
          end
        }
      }
    end

    # Les séances datées de la formation, dans l'ordre chronologique (v1).
    def class_sessions(activity, scope)
      scope.active.where(recordable_type: "ScheduleEntry", bucket_id: activity.id)
           .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
           .where("se.starts_at IS NOT NULL")
           .order(Arel.sql("se.starts_at ASC, recordings.id ASC"))
           .preload(:recordable)
    end

    private

    # « Week-end 1 · 3 oct. 2026 », comme `AcademioHelper#session_label`.
    def label(rec)
      entry = rec.recordable
      date = entry.starts_at && I18n.l(entry.starts_at.to_date, format: "%-d %b %Y").capitalize
      [ rec.title.presence, date ].compact.join(" · ")
    end

    def return_to(rec)
      fb = rec.recordable
      {
        id: rec.id,
        rating: fb.rating,
        rating_label: I18n.t("training.feedbacks.rating_option", count: fb.rating),
        recommend: fb.would_recommend,
        recommend_label: (fb.would_recommend ? I18n.t("training.feedbacks.recommends") : I18n.t("training.feedbacks.recommends_not") unless fb.would_recommend.nil?),
        comment: fb.comment.presence,
        date_label: I18n.l(rec.created_at.to_date, format: "%-d %b %Y").capitalize
      }
    end
  end
end
