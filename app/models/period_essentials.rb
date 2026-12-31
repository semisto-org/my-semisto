# v2 : « L'essentiel » d'une période (`activity#index` et `projects/activity#show`
# en v1, partial `activity/_digest`), pour l'app React. Ce modèle ne fait que
# METTRE EN FORME `Reports::ActivityDigest`, le même calcul que l'écran v1 :
# messages publiés, événements qui ont eu lieu (et qui y était), tâches
# terminées par projet, heures prestées par personne. La visibilité est celle du
# calcul (`Recording.visible_to`, hub et accès projet en SQL) : rien ici ne
# l'élargit. Les liens suivent `ProjectActivity.lien` (page React si elle existe,
# la v1 par /ouvrir sinon).
class PeriodEssentials
  def initialize(digest)
    @digest = digest
  end

  def as_json(*)
    d = @digest
    {
      period: d.period,
      periods: Reports::ActivityDigest::PERIODS,
      from: d.from.to_date.iso8601,
      until: d.to.to_date.iso8601,
      empty: d.empty?,
      counts: {
        messages: d.messages.size, events: d.events.size, tasks: d.completed_todos.size,
        hours: d.total_hours.to_f, hours_label: helps.hours_label(d.total_hours), people_hours: d.hours.size
      },
      max_tasks_per_project: Reports::ActivityDigest::TODOS_PER_PROJECT,
      messages: d.messages.map { |m| message(m) },
      events: d.events.map { |held| event(held) },
      tasks: d.completed_todos_by_project.map { |project, tasks| { project: badge(project), tasks: tasks.map { |t| task(t) } } },
      hours: d.hours.map { |l| hours(l) }
    }
  end

  private

  def helps = ApplicationController.helpers

  def badge(project)
    { id: project.id, name: project.name, pole: ProjectActivity.pole(project.pole) }
  end

  def person(user) = user && { id: user.id, name: user.display_name }

  def message(m)
    excerpt = m.recordable.body.to_plain_text.squish
    {
      recording_id: m.id,
      title: m.title.presence || helps.recordable_label("Message"),
      author: person(m.creator),
      date: m.created_at.to_date.iso8601,
      excerpt: excerpt.presence&.truncate(260),
      comments: @digest.comment_counts[m.id].to_i,
      project: badge(m.bucket),
      link: ProjectActivity.link(m)
    }
  end

  def event(held)
    entry = held.entry
    {
      recording_id: held.recording.id,
      title: held.recording.title,
      date: entry.starts_at.to_date.iso8601,
      all_day: entry.all_day?,
      start: (I18n.l(entry.starts_at, format: :heure) unless entry.all_day?),
      finish: (I18n.l(entry.ends_at, format: :heure) if entry.ends_at && !entry.all_day?),
      location: entry.location.presence,
      project: badge(held.recording.bucket),
      people: held.people.map { |u| person(u) },
      attendees: held.attended,
      link: ProjectActivity.link(held.recording)
    }
  end

  def task(t)
    todo = t.recordable
    {
      recording_id: t.id, title: t.title, finished_on: todo.completed_at.to_date.iso8601,
      by: person(todo.completer), link: ProjectActivity.link(t)
    }
  end

  def hours(row)
    {
      person: person(row.user), hours: row.hours.to_f, hours_label: helps.hours_label(row.hours),
      projects: row.projects.map { |project, h| { id: project.id, name: project.name, hours: h.to_f, hours_label: helps.hours_label(h) } }
    }
  end
end
