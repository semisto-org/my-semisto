class QuestionnairesController < ApplicationController
  before_action :require_hub

  def show
    @questionnaire = visible_recording!("Questionnaire", params[:id])
    @questions = @questionnaire.children.where(recordable_type: "Question").active.order(:created_at)
  end
end
