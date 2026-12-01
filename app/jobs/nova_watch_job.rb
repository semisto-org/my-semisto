# Veille de Nova (voir `NovaWatch`). Planifiée le lundi matin
# (config/recurring.yml) : sans argument, le job ne fait que DISTRIBUER — un job
# par projet qui a activé la veille. Un projet qui échoue (modèle en panne,
# donnée inattendue) n'empêche donc pas les autres d'être relus.
class NovaWatchJob < ApplicationJob
  queue_as :default

  def perform(project_id = nil)
    return NovaWatch.due.pluck(:id).each { |id| self.class.perform_later(id) } if project_id.nil?

    project = NovaWatch.due.find_by(id: project_id) or return
    Current.hub = project.hub
    NovaWatch.new(project).run!
  ensure
    Current.hub = nil
  end
end
