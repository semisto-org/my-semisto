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
# « Écrase » : un pôle qui porte au moins OVERWHELMING_THRESHOLD des projets à calendrier
# d'un hub (et au moins 5 projets — un hub de trois projets ne dit rien).
OVERWHELMING_THRESHOLD = 0.7

ActiveRecord::Base.while_preventing_writes do
  month  = (Date.parse("#{ENV['MOIS']}-01") rescue Date.current.beginning_of_month)
  range = month.beginning_of_month.beginning_of_day..month.end_of_month.end_of_day
  label = ->(kind) { I18n.t("enums.project_kind.#{kind}", locale: :fr, default: kind.to_s) }

  puts "Relevé des pôles — projets à calendrier (outil Calendrier visible), hors corbeille et gabarits"
  puts "Événements comptés sur #{I18n.l(month, format: '%B %Y', locale: :fr)} (non annulés, à la date de début)"
  puts

  alerts = []
  Hub.order(:id).each do |hub|
    projects = Project.where(hub: hub, is_template: false).where.not(status: "trashed").with_calendar.to_a
    next if projects.empty?

    events = Recording.where(recordable_type: "ScheduleEntry", bucket_id: projects.map(&:id))
                          .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                          .where(se: { starts_at: range, cancelled_at: nil })
    events = events.active if events.respond_to?(:active)
    by_project = events.group(:bucket_id).count

    puts "## #{hub.name} (hub #{hub.id}) — #{projects.size} projets à calendrier"
    puts format("   %-18s %-8s %9s %9s %6s  %s", "pôle (kind)", "couleur", "projets", "archivés", "évts", "part")
    total = projects.size
    projects.group_by(&:kind).sort_by { |_, ps| -ps.size }.each do |kind, ps|
      part = ps.size.fdiv(total)
      events_count = ps.sum { |p| by_project.fetch(p.id, 0) }
      puts format("   %-18s %-8s %9d %9d %6d  %5.1f %%",
                  "#{label.call(kind)} (#{kind})", ApplicationController.helpers.pole_hex(kind),
                  ps.size, ps.count(&:archived?), events_count, part * 100)
      if total >= 5 && part >= OVERWHELMING_THRESHOLD
        alerts << "#{hub.name} : « #{label.call(kind)} » porte #{ps.size}/#{total} projets à calendrier (#{(part * 100).round} %)"
      end
    end

    active = projects.reject(&:archived?).select { |p| by_project[p.id].to_i.positive? }
                    .sort_by { |p| -by_project[p.id] }.first(15)
    if active.any?
      puts "   Projets actifs qui ont des événements ce mois-là :"
      active.each { |p| puts format("     · %-40s %-18s %3d évts", p.name.truncate(40), label.call(p.kind), by_project[p.id]) }
    end
    puts
  end

  if alerts.any?
    puts "⚠ UN PÔLE ÉCRASE LES AUTRES :"
    alerts.each { |a| puts "  · #{a}" }
    puts "  → le calendrier sortira presque d'une seule couleur tant que les `kind` ne sont pas corrigés dans l'app."
  else
    puts "Aucun pôle n'écrase les autres (seuil #{(OVERWHELMING_THRESHOLD * 100).round} %)."
  end
end
