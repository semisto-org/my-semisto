# The activity created from an idea is announced: whoever answered its interest test
# receives the one e-mail they were promised, then the test closes. Each answer is
# marked before its e-mail leaves, so that running twice never writes twice.
class InterestAnnouncementJob < ApplicationJob
  queue_as :default

  def perform(project_id)
    project = Project.find_by(id: project_id)
    test = project&.idea_note&.interest_test
    return unless test && project.announce_to_interested? && project.announced?

    project.training_root.recordable.ensure_registration_token!
    test.close!
    test.answers.where(notified_at: nil).find_each do |answer|
      next if InterestAnswer.where(id: answer.id, notified_at: nil).update_all(notified_at: Time.current).zero?

      InterestMailer.registrations_open(answer, project).deliver_later
    end
    project.update_columns(announce_to_interested: false)
  end
end
