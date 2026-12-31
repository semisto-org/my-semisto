module Api
  module V1
    module Content
      # Les CHECK-INS par jeton, au geste près de l'écran (`QuestionsController`,
      # `AnswersController`, `CheckinOptoutsController`) : poser une question
      # (cadence, heure, interrogés), la corriger (pause admin comprise), y
      # répondre, et « Ne plus me poser cette question » / « Me la reposer ».
      class QuestionsController < BaseController
        QUESTION_FIELDS = %i[title frequency ask_hour paused participant_ids].freeze

        # POST /questionnaires/{id}/questions
        def create
          questionnaire = recording_of!("Questionnaire", params[:questionnaire_id])
          params.require(:title)
          recording = Question.post!(questionnaire, creator: Current.user, attrs: present_keys(*QUESTION_FIELDS))
          render_recording(recording, status: :created)
        end

        # PATCH /questions/{id} — par clé présente (`Question#revise!`).
        def update
          recording = recording_of!("Question", params[:id])
          recording.recordable.revised!(present_keys(*QUESTION_FIELDS))
          render_recording(recording.reload)
        end

        # POST /questions/{id}/answers
        def answer
          question = recording_of!("Question", params[:question_id])
          recording = Answer.post!(question, creator: Current.user, body: params.require(:body))
          render_recording(recording, status: :created)
        end

        # POST|DELETE /questions/{id}/checkin_optout — ISC-10/11 : une préférence
        # PERSONNELLE sur une question (comme l'écran, elle ne touche pas la
        # spine). Idempotents.
        def opt_out
          question = recording_of!("Question", params[:question_id])
          CheckinOptout.find_or_create_by!(question_recording: question, user: Current.user)
          render json: { opted_out: true, question_id: question.id }, status: :created
        end

        def opt_in
          question = recording_of!("Question", params[:question_id])
          CheckinOptout.where(question_recording: question, user: Current.user).destroy_all
          render json: { opted_out: false, question_id: question.id }
        end
      end
    end
  end
end
