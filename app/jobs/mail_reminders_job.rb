# Every morning: the conversations put « En attente » until today come back.
class MailRemindersJob < ApplicationJob
  def perform(today = Date.current)
    MailConversation.due(today).find_each(&:resurface!)
  end
end
