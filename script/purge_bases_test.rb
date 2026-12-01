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
# ── #1191 — LA LOGIQUE VIT MAINTENANT DANS `lib/bases_de_test.rb` ────────────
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
connexion = BasesDeTest::Connexion.ouvrir(BasesDeTest.configuration_serveur)

ligne_espace = BasesDeTest.alerte_espace
puts "#{ligne_espace}\n\n" if ligne_espace

racines = BasesDeTest.racines_vivantes(racine_courante: Rails.root.to_s)
proteges = BasesDeTest.proteges(racines: racines)
maintenant = Time.now
jours = BasesDeTest.jours_de_grace
passe = BasesDeTest::Passe.new(racine: Rails.root.to_s, connexion: connexion, maintenant: maintenant, jours: jours)
inventaire = passe.inventorier(connexion)
orphelines = BasesDeTest.orphelines(noms: inventaire.keys, proteges: proteges)
_mures, jeunes = passe.separer_par_age(orphelines, inventaire)

puts "#{inventaire.size} bases de test, #{proteges.size} répertoires vivants, #{orphelines.size} orphelines"

rapport_wt = BasesDeTest::Worktrees.ramasser(depot: Rails.root.to_s, maintenant: maintenant, sec: true)
if rapport_wt.abandon
  puts "\nWORKTREES : jugement impossible — #{rapport_wt.abandon}"
else
  termines = rapport_wt.candidats
  puts "\nWORKTREES (#{rapport_wt.examines} examinés) — #{termines.size} que le ramassage automatique considère comme TERMINÉS :"
  termines.each { |v| puts "  · #{v.chemin} [#{v.branche}] — #{v.motif}" }
  puts "  (aucun)" if termines.empty?
  puts "  Ces worktrees protègent encore leurs bases tant qu'ils existent ; la passe automatique les retire, ce script non."
end

puts "\nPROTÉGÉES (répertoires de travail existants) :"
proteges.sort.each { |p| puts "  · #{p}" }

taille = 0
unless orphelines.empty?
  taille = orphelines.sum do |nom|
    connexion.lignes("select pg_database_size(#{connexion.echapper(nom)})").flatten.first.to_i
  end
end
lisible = BasesDeTest::Rapport.new(octets: taille).octets_lisibles

puts "\nORPHELINES (#{lisible}) :"
orphelines.each do |o|
  age = inventaire[o] ? "#{((maintenant - inventaire[o]) / 86_400).floor} j" : "âge inconnu"
  marque = jeunes.include?(o) ? "  ← le ramassage automatique l'épargne (fenêtre #{jours} j)" : ""
  puts "  · #{o} (#{age})#{marque}"
end

if ENV["CONFIRM"] != "oui-supprimer"
  puts "\nRien n'a été touché. Pour supprimer : CONFIRM=oui-supprimer bin/rails runner script/purge_bases_test.rb"
  exit
end

supprimees = 0
orphelines.each do |d|
  next unless d.start_with?(BasesDeTest::PREFIXE)

  begin
    connexion.executer(%(DROP DATABASE IF EXISTS "#{d}"))
    supprimees += 1
    puts "supprimée : #{d}"
  rescue StandardError => e
    puts "REFUSÉE : #{d} — #{e.message.lines.first.to_s.strip}"
  end
end
puts "\n#{supprimees} bases supprimées, #{lisible} libérés."
connexion.fermer
