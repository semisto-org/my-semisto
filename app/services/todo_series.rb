# LA série d'une to-do récurrente (#601, Basecamp art. 1077).
#
# Le modèle de Basecamp, verbatim de leur doc : « The primary to-do (🔄) controls
# the schedule », « Individual instances (🗓️) are created automatically », « If a
# to-do isn't completed before the next one is created, it becomes overdue ».
# Autrement dit : les occurrences naissent AU FIL DU CALENDRIER, pas à
# l'achèvement. Cocher une occurrence n'en crée aucune — c'est le job quotidien
# qui avance, et c'est ce qui fait qu'une occurrence oubliée devient en retard au
# lieu de disparaître.
#
# Invariant du projet respecté : tout reste un `Recording`. La série est un
# Todo/Recording, chaque instance est un Todo/Recording complet — elle se coche,
# se commente, s'assigne, se met à la corbeille comme n'importe quelle tâche.
# Aucune architecture parallèle.
#
# Une seule instance d'avance : la liste montre le présent, pas cinquante lignes
# futures. C'est ce qui distingue ce service de `RecurrenceExpander` (calendrier),
# qui matérialise un horizon glissant de six mois parce qu'une GRILLE de mois doit
# montrer le futur, alors qu'une liste de tâches doit montrer ce qu'il y a à faire.
class TodoSeries
  # Les attributs qu'une occurrence hérite de sa série à sa NAISSANCE. Hérités,
  # puis indépendants : corriger une occurrence ne remonte pas à la série, et la
  # série ne réécrit pas les occurrences déjà nées (sauf re-génération explicite).
  def self.compose_instance!(series_todo, due_on:)
    new(series_todo).compose_instance!(due_on: due_on)
  end

  # Les attributs de récurrence d'une tâche qu'on crée, dérivés de ce qui a été
  # soumis. UN seul endroit décide, pour que l'écran et la spine posent la même
  # chose : une règle hors palette ne passe pas, et une règle sans échéance n'en
  # est pas une (elle n'aurait pas d'ancre d'où repartir — c'est aussi la raison
  # pour laquelle Basecamp cache le champ tant qu'aucune date n'est choisie).
  def self.recurrence_attributes(recurrence:, due_on:, recurrence_until: nil)
    rule = Todo.sanitize_recurrence(recurrence)
    rule = "none" if due_on.blank?
    {
      recurrence: rule,
      recurrence_role: rule == "none" ? "standalone" : "series",
      recurrence_until: rule == "none" ? nil : recurrence_until.presence
    }
  end

  def initialize(series_todo)
    @series = series_todo
  end

  def recording = @series.recording

  def schedule
    @schedule ||= RecurrenceSchedule.new(
      rule: @series.recurrence, anchor: @series.due_on, config: @series.recurrence_config
    )
  end

  # Les instances vivantes de la série (recording non corbeille/archivé), de la
  # plus ancienne à la plus récente.
  def instances
    Recording.active
             .where(recordable_type: "Todo", recordable_id: @series.series_instances.select(:id))
             .includes(:recordable)
             .sort_by { |r| r.recordable.due_on || Date.new(0) }
  end

  # La prochaine occurrence à faire naître, ou nil s'il n'y a rien à créer :
  # série sans règle, série sans ancre, série dont l'horizon est dépassé, ou
  # instance courante encore à venir (une seule d'avance).
  def next_due_on(today: Date.current)
    return nil unless @series.series? && @series.recurring? && @series.due_on

    derniere = instances.last&.recordable&.due_on
    if derniere.nil?
      # Plus aucune occurrence vivante (série neuve, ou futures jetées par un
      # changement de règle) : on repart de l'ancre si elle est encore devant,
      # sinon de la première occurrence à venir — jamais dans le passé, sinon un
      # changement de règle ressusciterait des retards déjà soldés.
      return @series.due_on if @series.due_on >= today && within_horizon?(@series.due_on)
      return schedule.next_after(today - 1, until_date: @series.recurrence_until)
    end

    # Une seule d'avance : tant que l'occurrence courante n'est pas échue, on
    # n'en crée pas. « Échue » = sa date est passée — c'est exactement le moment
    # où la suivante arrive et où l'oubliée devient en retard (art. 1077).
    return nil if derniere >= today

    schedule.next_after(derniere, until_date: @series.recurrence_until)
  end

  # L'AMORÇAGE, à la création de la série : la première occurrence tombe sur la
  # date choisie, point — même si elle est déjà passée. Choisir une échéance
  # d'hier et une règle hebdomadaire, c'est déclarer une tâche en retard qui se
  # répète ; sauter à la semaine prochaine effacerait en silence ce qu'on vient
  # de demander. La suite du planning, elle, appartient au job.
  def seed!
    return nil unless @series.series? && @series.recurring? && @series.due_on
    return nil unless within_horizon?(@series.due_on)
    return nil if instance_on?(@series.due_on)

    compose_instance!(due_on: @series.due_on)
  end

  # Fait naître l'occurrence suivante si elle est due. Idempotent : rappelé le
  # même jour, il ne crée rien de plus (la garde `next_due_on` + le verrou de
  # date font le travail).
  def advance!(today: Date.current)
    date = next_due_on(today: today)
    return nil unless date
    return nil if instance_on?(date)

    compose_instance!(due_on: date)
  end

  # Une occurrence : une tâche ordinaire du MÊME todolist, héritant du groupe,
  # des assignés, des guetteurs « quand c'est fait » (#600) et des notes.
  def compose_instance!(due_on:)
    parent = recording
    return nil unless parent

    instance = Todo.new(
      due_on: due_on,
      recurrence: "none",
      recurrence_role: "instance",
      series_id: @series.id
    )
    rec = Recording.compose!(
      bucket: parent.bucket, creator: parent.creator, parent: parent.parent,
      recordable: instance, title: parent.title
    )
    instance.update!(notes: @series.notes.to_trix_html) if @series.notes.present?
    instance.assignee_ids = @series.assignee_ids if @series.assignee_ids.any?
    instance.completion_watcher_ids = @series.completion_watcher_ids if @series.completion_watcher_ids.any?
    rec
  end

  # Après un changement de RÈGLE (ou de titre/assignés) : les occurrences
  # FUTURES non accomplies sont remplacées, les passées et les accomplies restent
  # intactes. Règle assumée, identique au calendrier (`requeue_instances`) : une
  # occurrence future retouchée à la main sera remplacée si la série change ensuite.
  def requeue!(today: Date.current)
    trash_future_instances!(today: today)
    advance!(today: today)
  end

  # Les occurrences à venir et non accomplies partent à la corbeille. Ce qui est
  # passé ou fait ne bouge pas : c'est du travail réel, pas une projection.
  def trash_future_instances!(today: Date.current)
    instances.each do |rec|
      todo = rec.recordable
      next if todo.completed?
      next if todo.due_on.nil? || todo.due_on < today
      rec.trash!
    end
  end

  # Arrêter la récurrence : les occurrences futures non accomplies partent, et la
  # série redevient une tâche ordinaire — avec son historique, ses commentaires et
  # ses occurrences passées, qui gardent leur lien.
  def stop!(today: Date.current)
    trash_future_instances!(today: today)
    @series.update!(recurrence: "none", recurrence_role: "standalone", recurrence_until: nil)
  end

  private

  def within_horizon?(date)
    @series.recurrence_until.nil? || date <= @series.recurrence_until
  end

  def instance_on?(date)
    instances.any? { |rec| rec.recordable.due_on == date }
  end
end
