class AnswersController < ApplicationController
  before_action :require_hub

  def create
    question = visible_recording!("Question", params[:question_id])
    Answer.post!(question, creator: Current.user, body: params.require(:answer).permit(:body)[:body])
    redirect_to question_path(question), notice: t("flash.answers.saved")
  end
end
