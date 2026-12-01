# "Ne plus me poser cette question" / "Me la reposer" (ISC-10/11). A light annexe
# on a check-in question: an opt-out row removes the current user from that one
# question's automatic reminders without touching the spine.
class CheckinOptoutsController < ApplicationController
  before_action :require_hub

  def create
    CheckinOptout.find_or_create_by!(question_recording: question, user: Current.user)
    redirect_to question_path(question), notice: t("flash.checkin_optouts.created")
  end

  def destroy
    CheckinOptout.where(question_recording: question, user: Current.user).destroy_all
    redirect_to question_path(question), notice: t("flash.checkin_optouts.destroyed")
  end

  private

  def question
    @question ||= visible_recording!("Question", params[:question_id])
  end
end
