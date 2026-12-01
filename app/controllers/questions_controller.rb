class QuestionsController < ApplicationController
  before_action :require_hub

  def create
    questionnaire = visible_recording!("Questionnaire", params[:questionnaire_id])
    # Parité interface ↔ API — la pose (cadence, heure, interrogés) vit au
    # modèle (`Question.post!`).
    Question.post!(questionnaire, creator: Current.user, attrs: question_params)
    redirect_to questionnaire_path(questionnaire), notice: t("flash.questions.created")
  end

  # 1051 §3.6 — Edit : question, cadence, heure, participants — et la pause
  # admin (« Ne plus poser cette question » / reprise), qui passe par ici
  # aussi : c'est une propriété de la question, pas un geste à part.
  def update
    recording = visible_recording!("Question", params[:id])
    # Parité interface ↔ API — la correction par clé présente vit au modèle
    # (`Question#revise!`).
    recording.recordable.revise!(question_params)
    redirect_to question_path(recording), notice: t("flash.questions.updated")
  end

  def show
    @question = visible_recording!("Question", params[:id])
    @answers = @question.children.where(recordable_type: "Answer").order(:created_at)
    # 1051 — l'utilisateur a-t-il déjà demandé qu'on ne lui pose plus la question ?
    @opted_out = CheckinOptout.exists?(question_recording: @question, user: Current.user)
  end

  private

  def question_params
    params.require(:question).permit(:title, :frequency, :ask_hour, :paused, participant_ids: [])
  end
end
