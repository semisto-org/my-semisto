# Le ménage des événements Google orphelins (Michael, 2026-12-16) : les doublons
# laissés dans l'agenda `google@semisto.org` (et donc dans celui de chaque
# invité) que plus aucune fiche My Semisto ne tient. Voir
# `GoogleCalendar::Orphans` pour la règle.
#
#   bin/rails google_calendar:orphans                         # liste, ne touche à rien
#   CONFIRM=oui-supprimer bin/rails google_calendar:orphans   # supprime les orphelins
#
# Variantes :
#   FROM=2026-11-01   à partir de cette date (défaut : aujourd'hui)
#   NOTIFY=1          prévenir les invités par e-mail (défaut : suppression silencieuse)
namespace :google_calendar do
  desc "Liste (et supprime avec CONFIRM=oui-supprimer) les événements Google que plus aucune fiche ne tient."
  task orphans: :environment do
    unless GoogleCalendar::Config.available?
      abort "[google_calendar:orphans] Google Agenda n'est pas configuré : #{GoogleCalendar::Config.missing.join(", ")}"
    end

    since = ENV["FROM"].present? ? Time.zone.parse(ENV["FROM"]) : Time.current.beginning_of_day
    sweep = GoogleCalendar::Orphans.new(since: since)
    findings = sweep.findings

    puts "[google_calendar:orphans] #{findings.size} événement(s) depuis le #{since.to_date} dans l'agenda #{GoogleCalendar::Config.account}"
    { orphan: "À SUPPRIMER", unknown: "Inconnus (jamais touchés)" }.each do |verdict, label|
      rows = findings.select { |f| f.verdict == verdict }.sort_by(&:starts)
      puts "\n#{label} : #{rows.size}"
      rows.each { |f| puts "  #{f.starts.to_s[0, 16].ljust(16)}  #{f.title.truncate(50).ljust(50)}  #{f.reason}" }
    end
    puts "\nTenus par leur fiche (gardés) : #{findings.count { |f| f.verdict == :keep }}"

    if ENV["CONFIRM"] == "oui-supprimer"
      count = sweep.delete!(notify: ENV["NOTIFY"] == "1")
      puts "\n[google_calendar:orphans] #{count} événement(s) supprimé(s)."
    elsif sweep.orphans.any?
      puts "\nRien n'a été touché. Pour supprimer : CONFIRM=oui-supprimer bin/rails google_calendar:orphans"
    end
  end
end
