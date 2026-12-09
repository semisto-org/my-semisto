# v2 : « L'essentiel » d'une période (`activity#index` et `projects/activity#show`
# en v1, partial `activity/_digest`), pour l'app React. Ce modèle ne fait que
# METTRE EN FORME `Reports::ActivityDigest`, le même calcul que l'écran v1 :
# messages publiés, événements qui ont eu lieu (et qui y était), tâches
# terminées par projet, heures prestées par personne. La visibilité est celle du
# calcul (`Recording.visible_to`, hub et accès projet en SQL) : rien ici ne
# l'élargit. Les liens suivent `ActiviteDuProjet.lien` (page React si elle existe,
# la v1 par /ouvrir sinon).
class EssentielDeLaPeriode
  def initialize(digest)
    @digest = digest
  end

  def as_json(*)
    d = @digest
    {
      periode: d.period,
      periodes: Reports::ActivityDigest::PERIODS,
      du: d.from.to_date.iso8601,
      au: d.to.to_date.iso8601,
      vide: d.empty?,
      compteurs: {
        messages: d.messages.size, evenements: d.events.size, taches: d.completed_todos.size,
        heures: d.total_hours.to_f, heures_label: aides.hours_label(d.total_hours), personnes_heures: d.hours.size
      },
      taches_par_projet_max: Reports::ActivityDigest::TODOS_PER_PROJECT,
      messages: d.messages.map { |m| message(m) },
      evenements: d.events.map { |tenu| evenement(tenu) },
      taches: d.completed_todos_by_project.map { |projet, taches| { projet: pastille(projet), taches: taches.map { |t| tache(t) } } },
      heures: d.hours.map { |l| heures(l) }
    }
  end

  private

  def aides = ApplicationController.helpers

  def pastille(projet)
    { id: projet.id, name: projet.name, pole: ActiviteDuProjet.pole(projet.pole) }
  end

  def personne(user) = user && { id: user.id, name: user.display_name }

  def message(m)
    extrait = m.recordable.body.to_plain_text.squish
    {
      recording_id: m.id,
      titre: m.title.presence || aides.recordable_label("Message"),
      auteur: personne(m.creator),
      date: m.created_at.to_date.iso8601,
      extrait: extrait.presence&.truncate(260),
      commentaires: @digest.comment_counts[m.id].to_i,
      projet: pastille(m.bucket),
      lien: ActiviteDuProjet.lien(m)
    }
  end

  def evenement(tenu)
    entree = tenu.entry
    {
      recording_id: tenu.recording.id,
      titre: tenu.recording.title,
      date: entree.starts_at.to_date.iso8601,
      toute_la_journee: entree.all_day?,
      debut: (I18n.l(entree.starts_at, format: :heure) unless entree.all_day?),
      fin: (I18n.l(entree.ends_at, format: :heure) if entree.ends_at && !entree.all_day?),
      lieu: entree.location.presence,
      projet: pastille(tenu.recording.bucket),
      personnes: tenu.people.map { |u| personne(u) },
      presents: tenu.attended,
      lien: ActiviteDuProjet.lien(tenu.recording)
    }
  end

  def tache(t)
    todo = t.recordable
    {
      recording_id: t.id, titre: t.title, terminee_le: todo.completed_at.to_date.iso8601,
      par: personne(todo.completer), lien: ActiviteDuProjet.lien(t)
    }
  end

  def heures(ligne)
    {
      personne: personne(ligne.user), heures: ligne.hours.to_f, heures_label: aides.hours_label(ligne.hours),
      projets: ligne.projects.map { |projet, h| { id: projet.id, name: projet.name, heures: h.to_f, heures_label: aides.hours_label(h) } }
    }
  end
end
