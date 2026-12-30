# Every night, what is missing on the cards of each hub is looked for again
# (« À compléter », 2026-12-30). Nothing is written on a card.
class ContactCompletionJob < ApplicationJob
  queue_as :default

  def perform
    Hub.find_each { |hub| ContactCompletion.new(hub).refresh! }
  end
end
