class QuestionnairesController < ApplicationController
  before_action :require_hub

  # Les check-ins sont un outil caché (décision 2026-12-04) sans écran React :
  # l'adresse v1 mène au projet, en React. La garde de visibilité reste celle de
  # la v1 (404 pour qui ne voit pas l'outil).
  def show
    questionnaire = visible_recording!("Questionnaire", params[:id])
    redirect_to "/app/projects/#{questionnaire.bucket_id}"
  end
end
