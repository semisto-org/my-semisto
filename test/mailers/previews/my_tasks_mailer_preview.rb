# Preview all emails at http://localhost:3000/rails/mailers/my_tasks_mailer
#
# #886 — l'hebdo des tâches se JUGE, il ne se devine pas. « Colle à l'UI de
# Terranova » n'est pas une assertion : c'est un coup d'œil, et une preview est
# la seule façon de le donner sans envoyer de courrier.
class MyTasksMailerPreview < ActionMailer::Preview
  # Preview at http://localhost:3000/rails/mailers/my_tasks_mailer/weekly
  def weekly
    MyTasksMailer.weekly(personne_avec_taches || User.take)
  end

  private

  # La première personne qui a vraiment des tâches ouvertes : sur une base de dev
  # vide, une preview qui rend `nil` n'apprend rien — celle-ci dit au moins qui
  # elle a essayé.
  def personne_avec_taches
    User.where(kind: "human").joins(:memberships).distinct.find do |u|
      u.hubs.any? { |hub| MyTasksQuery.new(u, hub).open_recordings.any? }
    end
  end
end
