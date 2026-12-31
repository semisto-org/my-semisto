module Academio
  # 2026-10-28 — LES VARIABLES d'un email du workflow ({prenom}, {lieu}…),
  # remplacées à l'envoi par les valeurs de la session.
  #
  # Une variable citée sans valeur (pas de lieu choisi, pas encore de date)
  # RETIENT l'email : mieux vaut une tâche « compléter le lieu » qu'un message
  # parti avec un trou — critique UX du 2026-10-28.
  class WorkflowVariables
    PATTERN = /\{([a-z_]+)\}/

    def initialize(run, planner: WorkflowPlanner.new(run.project))
      @run = run
      @project = run.project
      @planner = planner
    end

    # Les valeurs communes à tous les destinataires.
    def values
      @values ||= {
        "activite" => @project.training_type&.name,
        "session" => @project.name,
        "date_debut" => (I18n.l(start_on, format: :activity_day) if start_on),
        "heure_debut" => start_time,
        "lieu" => location_name,
        "adresse_lieu" => @project.training_location&.address.presence,
        "lien_covoiturage" => MySemisto::Routing.activity_url(@project.id),
        "lien_my_semisto" => MySemisto::Routing.activity_url(@project.id),
        "liste_participants" => participant_names.presence&.join(", "),
        "echeance" => (I18n.l(@run.due_at.to_date, format: :activity_day) if @run.due_at)
      }
    end

    # Les variables citées qui n'ont pas de valeur. {prenom} est toujours connu
    # (au pire, rien n'est écrit) : il ne retient jamais un envoi.
    def missing(action)
      action.cited_variables.select { |name| WorkflowAction::VARIABLES.include?(name) && name != "prenom" && values[name].blank? }
    end

    def subject(action, first_name: nil) = replace(action.subject.to_s, first_name, html: false)

    def body(action, first_name: nil) = replace(action.body&.body&.to_html.to_s, first_name, html: true)

    private

    def replace(text, first_name, html:)
      text.gsub(PATTERN) do |token|
        name = Regexp.last_match(1)
        next token unless WorkflowAction::VARIABLES.include?(name)

        value = name == "prenom" ? first_name.to_s : values[name].to_s
        html ? ERB::Util.html_escape(value) : value
      end.gsub(/[ \t]+([,.!?])/, '\1')
    end

    # La date de l'occurrence (le module, la journée), sinon le premier jour.
    def start_on = @run.occurrence_on && @run.step&.day_anchor? && @run.step.anchor != "last_day" ? @run.occurrence_on : @planner.days.first

    def start_time
      day = start_on or return nil
      entry = class_sessions_on(day).first or return nil
      return nil if entry.all_day?

      time = entry.starts_at.in_time_zone
      "#{time.hour}h#{format('%02d', time.min) unless time.min.zero?}"
    end

    def location_name
      @project.training_location&.name.presence || (start_on && class_sessions_on(start_on).filter_map { |e| e.location.presence }.first)
    end

    def class_sessions_on(day)
      @planner.class_sessions.select do |entry|
        first = entry.starts_at.in_time_zone.to_date
        (first..[ (entry.ends_at || entry.starts_at).in_time_zone.to_date, first ].max).cover?(day)
      end
    end

    def participant_names
      Academio::TrainingMessages.recipients_for(@project).filter_map(&:name).sort
    end
  end
end
