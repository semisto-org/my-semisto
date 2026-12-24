# « Créer une tâche depuis l'email », and where it may go: to oneself, to the
# tasks of the collective, or to a project one may write in (`TaskPlaces`).
class MailTasks
  MINE = TaskPlaces::MINE
  Refused = TaskPlaces::Refused

  delegate :places, :people, to: :@places

  def initialize(user, hub)
    @user = user
    @places = TaskPlaces.new(user, hub)
  end

  def create!(conversation, title:, place:, due_on: nil, assignee_id: nil, link:)
    MailTask.transaction do
      made = @places.make!(title: title, place: place, due_on: due_on, assignee_id: assignee_id, notes: notes(conversation, link))
      MailTask.create!(mail_conversation: conversation, author: @user, **made)
    end
  end

  private

  def notes(conversation, link)
    who = conversation.correspondent_name.presence || conversation.correspondent_email
    subject = ERB::Util.html_escape(conversation.subject.presence || I18n.t("mail_tasks.no_subject"))
    I18n.t("mail_tasks.notes_html", link: %(<a href="#{ERB::Util.html_escape(link)}">#{subject}</a>), who: ERB::Util.html_escape(who))
  end
end
