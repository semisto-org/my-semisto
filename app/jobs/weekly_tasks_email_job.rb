# « Emailing tasks every Monday » — leur envoi hebdomadaire, relevé sur la barre
# de « My tasks » le 2026-08-02.
#
# Opt-in, comme le résumé quotidien (#558) : allumer un envoi pour tout le monde
# à la faveur d'un déploiement, c'est écrire à des gens qui n'ont rien demandé.
class WeeklyTasksEmailJob < ApplicationJob
  queue_as :default

  def perform
    User.where(kind: "human", weekly_tasks_email_enabled: true).find_each do |user|
      MyTasksMailer.weekly(user).deliver_later
    end
  end
end
