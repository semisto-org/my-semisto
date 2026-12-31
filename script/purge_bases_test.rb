# #968 — LISTER (et seulement sur demande explicite, supprimer) les bases de test
# orphelines laissées par d'anciens répertoires de travail.
#
# Avant #968, le nom de la base de test se dérivait de la BRANCHE ou se posait à
# la main : chaque worktree abandonné laissait donc sa base derrière lui. Elles ne
# gênent personne, mais elles occupent le disque et brouillent un `psql -l`.
#
#   bin/rails runner script/purge_bases_test.rb              # LISTE, ne touche à rien
#   CONFIRM=oui-supprimer bin/rails runner script/purge_bases_test.rb
#
# La suppression est DÉFINITIVE et demande donc une confirmation explicite
# (règle Michael, 2026-08-05). Les bases des répertoires de travail VIVANTS sont
# protégées : on ne propose que ce qui ne correspond à aucun worktree existant.
#
# ── #1191 — LA LOGIQUE VIT MAINTENANT DANS `lib/bases_of_test.rb` ────────────
#
# Ce script reste LA porte manuelle, au comportement inchangé : il liste tout,
# et ne supprime que sous `CONFIRM`. Il ne recopie plus les règles (nommage,
# parenté des bases de workers, répertoires vivants) — il appelle les mêmes que
# le ramassage automatique, pour que les deux ne puissent pas diverger. La seule
# différence assumée : ici, PAS de fenêtre d'âge. Un humain qui tape
# `CONFIRM=oui-supprimer` a déjà décidé ; la fenêtre des 7 jours est une
# prudence de robot, pas une prudence d'humain. Les bases que le ramassage
# automatique épargnerait encore sont signalées comme telles.
#
# ── #1236 — LE RAPPORT DIT AUSSI CE QUE LES WORKTREES PROTÈGENT ─────────────
#
# C'est ce rapport qui a servi à mesurer l'incident du 2026-09-15, et c'est lui
# qui mentait le plus utilement : il annonçait « 762 Mo d'orphelines » alors que
# 20 Go dormaient derrière 32 worktrees dont la moitié étaient abandonnés. Il
# liste donc maintenant les worktrees d'agent que le ramassage automatique
# considère comme TERMINÉS, avec le motif de chaque décision — À SEC, sans
# jamais rien retirer : ce script est la porte manuelle, et retirer un
# répertoire de travail n'est pas un geste qu'on découvre dans un `puts`.
connection = BasesOfTest::SignIn.ouvrir(BasesOfTest.server_configuration)

space_row = BasesOfTest.space_alert
puts "#{space_row}\n\n" if space_row

roots = BasesOfTest.live_roots(current_root: Rails.root.to_s)
protected = BasesOfTest.protected_ones(racines: roots)
now = Time.now
days = BasesOfTest.grace_days
past = BasesOfTest::PastView.new(racine: Rails.root.to_s, connexion: connection, now: now, jours: days)
inventory = past.take_inventory(connection)
orphaned = BasesOfTest.orphaned(noms: inventory.keys, protected_ones: protected)
_mature, young = past.separate_by_age(orphaned, inventory)

puts "#{inventory.size} bases de test, #{protected.size} répertoires vivants, #{orphaned.size} orphelines"

wt_ratio = BasesOfTest::Worktrees.collect_garbage(depot: Rails.root.to_s, now: now, sec: true)
if wt_ratio.abandon
  puts "\nWORKTREES : jugement impossible — #{wt_ratio.abandon}"
else
  finished = wt_ratio.candidates
  puts "\nWORKTREES (#{wt_ratio.examines} examinés) — #{finished.size} que le ramassage automatique considère comme TERMINÉS :"
  finished.each { |v| puts "  · #{v.chemin} [#{v.branch}] — #{v.block_pattern}" }
  puts "  (aucun)" if finished.empty?
  puts "  Ces worktrees protègent encore leurs bases tant qu'ils existent ; la passe automatique les retire, ce script non."
end

puts "\nPROTÉGÉES (répertoires de travail existants) :"
protected.sort.each { |p| puts "  · #{p}" }

size = 0
unless orphaned.empty?
  size = orphaned.sum do |name|
    connection.slack_lines("select pg_database_size(#{connection.escape(name)})").flatten.first.to_i
  end
end
readable = BasesOfTest::ReportView.new(octets: size).readable_bytes

puts "\nORPHELINES (#{readable}) :"
orphaned.each do |o|
  age = inventory[o] ? "#{((now - inventory[o]) / 86_400).floor} j" : "âge inconnu"
  mark = young.include?(o) ? "  ← le ramassage automatique l'épargne (fenêtre #{days} j)" : ""
  puts "  · #{o} (#{age})#{mark}"
end

if ENV["CONFIRM"] != "oui-supprimer"
  puts "\nRien n'a été touché. Pour supprimer : CONFIRM=oui-supprimer bin/rails runner script/purge_bases_test.rb"
  exit
end

deleted = 0
orphaned.each do |d|
  next unless d.start_with?(BasesOfTest::PREFIX)

  begin
    connection.run_code(%(DROP DATABASE IF EXISTS "#{d}"))
    deleted += 1
    puts "supprimée : #{d}"
  rescue StandardError => e
    puts "REFUSÉE : #{d} — #{e.message.lines.first.to_s.strip}"
  end
end
puts "\n#{deleted} bases supprimées, #{readable} libérés."
connection.close
