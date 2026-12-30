# frozen_string_literal: true

# ── AMORÇAGE D'UNE INSTALLATION TERRANOVA ────────────────────────────────────
#
# Ce fichier est le seul contrat ÉCRIT de ce qu'est une installation valide :
# ce qu'un hub doit porter pour que l'application s'ouvre sur quelque chose.
# Il est joué à la main (`bin/rails db:seed`) et, surtout, AU BOOT DU CONTENEUR :
# `bin/docker-entrypoint` lance `db:prepare`, qui charge le schéma PUIS les seeds
# quand la base vient d'être créée. Un seed cassé n'est donc pas un inconfort de
# dév — c'est un déploiement qui ne démarre pas sur une base neuve.
#
# ── L'ORDRE N'EST PAS DÉCORATIF (#1098) ──────────────────────────────────────
#
# Depuis #405 (structures juridiques, phase 2), on n'adhère pas « à un hub » mais
# À UNE STRUCTURE de ce hub : `MemberEnrollment` inclut `BelongsToStructure`, qui
# rattache par défaut à `Structure.default_for(hub)` et refuse l'enregistrement
# quand il n'y en a aucune. Or `Membership#ensure_member_enrollment` crée une
# adhésion dès qu'un humain reçoit un accès staff. Créer une adhésion avant
# d'avoir une structure lève « Structure doit exister », et le seed s'arrêtait là.
#
# C'est la VALIDATION qui a raison, pas le seed : une adhésion sans structure ne
# veut rien dire côté métier (on cotise à l'ASBL Semisto, pas à un hub abstrait).
# La preuve que c'est l'ordre qui manquait, et non la règle qui serait trop
# stricte : `Hub.provision!` — le chemin canonique de création d'un hub, celui de
# l'interface réseau superadmin — appelle déjà `ensure_default_structure!` juste
# avant sa première `Membership`, avec ce commentaire, depuis #405. Le seed était
# le dernier chemin de création resté en arrière. On le remet dans le rang ; on ne
# désactive ni la validation, ni le callback.
#
# ── IDEMPOTENCE ──────────────────────────────────────────────────────────────
#
# Chaque étape est gardée (`find_or_create_by!`, `ensure_*!`, `poser`) : rejouer
# `db:seed` sur une base déjà semée ne lève rien et ne duplique rien. Le décompte
# imprimé à la fin le montre — un second passage affiche « +0 » partout.
#
# ── CE QUE LA PRODUCTION REÇOIT, ET CE QU'ELLE NE REÇOIT PAS ─────────────────
#
# Le SOCLE est posé partout : hub, structure par défaut, admin, Nova, QG, pôles,
# barème de cotisation, deux projets de démarrage outillés. Le CONTENU de
# démonstration (des coéquipiers, un message, des tâches, du chat) ne l'est que
# hors production — c'est la doctrine de #893, écrite en tête de `lib/tasks/demo.rake` :
# « l'agent livre l'OUTIL et la procédure, il ne peuple jamais la production de son
# propre chef ». Pour une vraie démo, riche et retirable : `bin/rails demo:seed`.
#
# Réglages : SEED_ADMIN_EMAIL / SEED_ADMIN_PASSWORD pour un identifiant connu.

# Tout est en variables LOCALES — pas de constante, pas de `def` au niveau racine.
# Le banc de #1098 charge ce fichier DEUX FOIS dans le même processus pour prouver
# l'idempotence : une constante y hurlerait « already initialized constant » et une
# méthode racine resterait collée à Object pour tous les tests suivants.
sown_types = {
  "Hub" => Hub, "Structure" => Structure, "User" => User, "Membership" => Membership,
  "MemberEnrollment" => MemberEnrollment, "MembershipFeeRate" => MembershipFeeRate,
  "Pole" => Pole, "Project" => Project, "ProjectMembership" => ProjectMembership,
  "Tool" => Tool, "Recording" => Recording, "CampfireLine" => CampfireLine
}.freeze

countdown = -> { sown_types.transform_values(&:count) }

# Un recordable n'est posé que s'il n'existe pas déjà sous ce titre, dans ce
# projet, pour ce type — la clé d'idempotence du contenu (patron `Demo::Seeder`).
set = lambda do |project, creator, type:, titre:, parent: nil, &block|
  project.recordings.find_by(recordable_type: type, title: titre) ||
    Recording.compose!(bucket: project, creator: creator, parent: parent, title: titre, recordable: block.call)
end

# Le garde porte sur CHAQUE étape et non sur le bloc entier : un projet créé à
# moitié (interruption, ancien seed cassé) se répare au passage suivant au lieu
# de rester bancal pour toujours.
startup_project = lambda do |hub_project, admin_project, nom:, kind:, outils:|
  project = hub_project.projects.find_by(name: nom) ||
           Project.create!(hub: hub_project, name: nom, kind: kind, creator: admin_project)
  project.project_memberships.find_or_create_by!(user: admin_project)
  outils.each do |kind_tool, name_tool|
    next if project.tools.exists?(kind: kind_tool)
    project.install_tool!(kind: kind_tool, name: name_tool, creator: admin_project)
  end
  project
end

before = countdown.call

hub = Hub.find_or_create_by!(name: "Semisto Wallonie") { |h| h.country = "BE" }

# #405/#1098 — LA STRUCTURE AVANT TOUTE ADHÉSION. Cette ligne doit rester la
# première chose faite au hub : la `Membership` ci-dessous en dépend.
hub.ensure_default_structure!

admin = User.find_or_create_by!(email_address: ENV.fetch("SEED_ADMIN_EMAIL", "m.brasseur@exemple.org")) do |u|
  u.first_name, u.last_name = "Michael", "Brasseur" # #1063 — deux champs
  u.kind = "human"
  u.password = ENV.fetch("SEED_ADMIN_PASSWORD") { "change-me-#{SecureRandom.hex(6)}" }
end
Membership.find_or_create_by!(user: admin, hub: hub) { |m| m.role = "admin" }

# Every hub gets a default HQ project (ISC-38).
hub.ensure_hq!(admin)

# Nova joins the hub as an AI member.
Membership.find_or_create_by!(user: User.nova, hub: hub) { |m| m.role = "member" }

hub.ensure_default_poles!

circle = startup_project.call(hub, admin, nom: "Cercle interne", kind: "circle", outils: [
  [ "message_board", "Annonces" ], [ "todoset", "Tâches" ], [ "campfire", "Chat" ]
])

startup_project.call(hub, admin, nom: "Jardin-forêt démo", kind: "design", outils: [
  [ "palette", "Palette végétale" ], [ "plan", "Plan" ], [ "reporting", "Reporting" ]
])

# Epic #355 — barème de cotisation par hub (adhérent 20 €, effectif 60 €), valide
# 2026-01-01 → 2027-12-31. Idempotent (clé : hub + type + valid_from).
Hub.find_each do |h|
  { "adherent" => 2000, "effectif" => 6000 }.each do |type, cents|
    MembershipFeeRate.find_or_create_by!(hub: h, membership_type: type, valid_from: Date.new(2026, 1, 1)) do |r|
      r.amount_cents = cents
      r.valid_until = Date.new(2027, 12, 31)
    end
  end
end

# ── HORS PRODUCTION — DE QUOI REGARDER UN ÉCRAN ──────────────────────────────
#
# Une base de dév vide est indistinguable d'une base cassée (#1098) : sans
# coéquipiers ni enregistrements, chaque écran s'ouvre sur son état vide et l'on
# ne peut rien comparer d'une session à l'autre. Ce bloc reste sobre — la démo
# riche, elle, est un geste de Michael (`bin/rails demo:seed`, #893).
#
# `Current.user` n'est JAMAIS posé ici : toute la notification de l'app est gardée
# dessus (`Recording#notifier_les_abonnes_du_conteneur`, `Assigning#notify_assignee`,
# `MentionScan`). Aucun e-mail ne part de ce fichier.
if Rails.env.local?
  teammates = [
    [ "Camille", "Delvaux" ], [ "Youssef", "Benali" ], [ "Margot", "Lenoir" ]
  ].map do |first_name, name|
    person = User.find_or_create_by!(email_address: "#{first_name.parameterize}.#{name.parameterize}@demo.invalid") do |u|
      u.first_name, u.last_name = first_name, name
      u.kind = "human"
      u.password = "password"
    end
    Membership.find_or_create_by!(user: person, hub: hub) { |m| m.role = "member" }
    circle.project_memberships.find_or_create_by!(user: person)
    person
  end

  announcements = circle.tools.find_by(kind: "message_board").root_recording
  set.call(circle, admin, type: "Message", titre: "Bienvenue dans le cercle interne", parent: announcements) do
    Message.new(body: "<div>Ce projet est le point de rendez-vous du hub : les annonces qui concernent " \
                      "tout le monde, les tâches transverses et le salon de discussion. " \
                      "Chaque outil s'ajoute ou se retire depuis le menu du projet.</div>")
  end

  todoset = circle.tools.find_by(kind: "todoset").root_recording
  list = set.call(circle, admin, type: "Todolist", titre: "Prise en main", parent: todoset) { Todolist.new }
  [
    [ "Poser son mot de passe et compléter son profil", Date.current + 3, false ],
    [ "Faire le tour des outils du Cercle interne", Date.current + 7, false ],
    [ "Créer son premier projet", Date.current - 2, true ]
  ].each_with_index do |(title, due_date, done), i|
    task = set.call(circle, admin, type: "Todo", titre: title, parent: list) do
      Todo.new(due_on: due_date, completed: done, completed_at: done ? due_date.to_time : nil,
               completer: done ? admin : nil)
    end
    task.recordable.assignee_ids = [ teammates[i].id ] if task.recordable.assignees.empty?
  end

  channel = circle.tools.find_by(kind: "campfire").root_recording.recordable
  [
    "Le salon est ouvert — c'est ici qu'on se parle quand ça ne mérite pas un message.",
    "Rappel : les annonces qui doivent laisser une trace vont dans le tableau, pas ici."
  ].each do |text|
    next if channel.lines.exists?(body: text)
    channel.lines.create!(creator: admin, body: text)
  end
end

# ── LE RELEVÉ ────────────────────────────────────────────────────────────────
# Ce que la base porte, et ce que CE passage y a ajouté. Un second `db:seed`
# affiche « +0 » partout : c'est la preuve d'idempotence, lisible sans outil.
after = countdown.call
puts "[seed] hub « #{hub.name} » — admin #{admin.email_address}"
sown_types.each_key do |type|
  puts format("[seed] %-18s %4d  (%+d)", type, after[type], after[type] - before[type])
end
puts "[seed] démonstration riche et retirable : bin/rails demo:seed (voir docs/demo-projects.md)"
