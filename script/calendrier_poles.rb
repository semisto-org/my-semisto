# #1379 (ISC-1461) — RELEVÉ DES PÔLES DU CALENDRIER. Lecture seule.
#
# Depuis #1379, la couleur du calendrier du hub vient du TYPE du projet
# (`Project#kind` → `ApplicationHelper::POLE_HEX`) et non plus de
# `project.color`. Ce relevé dit, hub par hub, comment les projets qui ont un
# calendrier se répartissent entre les pôles — et donc si l'écran va vraiment
# se colorer, ou sortir d'une seule couleur parce qu'un pôle écrase les autres
# (le cas redouté : presque tout en « Standard », prune).
#
# Corriger un `kind` mal renseigné est une donnée qu'on reprend dans l'app,
# projet par projet : ce script ne change RIEN (toutes les requêtes passent
# sous `while_preventing_writes`, une écriture lèverait).
#
#   bin/rails runner script/calendrier_poles.rb
#   MOIS=2026-09 bin/rails runner script/calendrier_poles.rb   # compte les événements d'un autre mois
#
# « Écrase » : un pôle qui porte au moins SEUIL_ECRASANT des projets à calendrier
# d'un hub (et au moins 5 projets — un hub de trois projets ne dit rien).
SEUIL_ECRASANT = 0.7

ActiveRecord::Base.while_preventing_writes do
  mois  = (Date.parse("#{ENV['MOIS']}-01") rescue Date.current.beginning_of_month)
  plage = mois.beginning_of_month.beginning_of_day..mois.end_of_month.end_of_day
  libelle = ->(kind) { I18n.t("enums.project_kind.#{kind}", locale: :fr, default: kind.to_s) }

  puts "Relevé des pôles — projets à calendrier (outil Calendrier visible), hors corbeille et gabarits"
  puts "Événements comptés sur #{I18n.l(mois, format: '%B %Y', locale: :fr)} (non annulés, à la date de début)"
  puts

  alertes = []
  Hub.order(:id).each do |hub|
    projets = Project.where(hub: hub, is_template: false).where.not(status: "trashed").with_calendar.to_a
    next if projets.empty?

    evenements = Recording.where(recordable_type: "ScheduleEntry", bucket_id: projets.map(&:id))
                          .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                          .where(se: { starts_at: plage, cancelled_at: nil })
    evenements = evenements.active if evenements.respond_to?(:active)
    par_projet = evenements.group(:bucket_id).count

    puts "## #{hub.name} (hub #{hub.id}) — #{projets.size} projets à calendrier"
    puts format("   %-18s %-8s %9s %9s %6s  %s", "pôle (kind)", "couleur", "projets", "archivés", "évts", "part")
    total = projets.size
    projets.group_by(&:kind).sort_by { |_, ps| -ps.size }.each do |kind, ps|
      part = ps.size.fdiv(total)
      nb_evts = ps.sum { |p| par_projet.fetch(p.id, 0) }
      puts format("   %-18s %-8s %9d %9d %6d  %5.1f %%",
                  "#{libelle.call(kind)} (#{kind})", ApplicationController.helpers.pole_hex(kind),
                  ps.size, ps.count(&:archived?), nb_evts, part * 100)
      if total >= 5 && part >= SEUIL_ECRASANT
        alertes << "#{hub.name} : « #{libelle.call(kind)} » porte #{ps.size}/#{total} projets à calendrier (#{(part * 100).round} %)"
      end
    end

    actifs = projets.reject(&:archived?).select { |p| par_projet[p.id].to_i.positive? }
                    .sort_by { |p| -par_projet[p.id] }.first(15)
    if actifs.any?
      puts "   Projets actifs qui ont des événements ce mois-là :"
      actifs.each { |p| puts format("     · %-40s %-18s %3d évts", p.name.truncate(40), libelle.call(p.kind), par_projet[p.id]) }
    end
    puts
  end

  if alertes.any?
    puts "⚠ UN PÔLE ÉCRASE LES AUTRES :"
    alertes.each { |a| puts "  · #{a}" }
    puts "  → le calendrier sortira presque d'une seule couleur tant que les `kind` ne sont pas corrigés dans l'app."
  else
    puts "Aucun pôle n'écrase les autres (seuil #{(SEUIL_ECRASANT * 100).round} %)."
  end
end
