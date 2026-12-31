# ISC-623 (#779) — LE SAVOIR FONDATEUR de Nova, semé en base plutôt qu'écrit à
# la main dans un écran.
#
# Le catalogue des savoirs (ISC-618) démarre vide, et le premier savoir à y
# mettre n'est pas du savoir métier : c'est le MODE D'EMPLOI DE TERRANOVA pour
# Nova elle-même. Sans lui, elle découvre le terrain à l'aveugle à chaque
# conversation — elle ignore que `search_recordings` ne cherche que dans les
# titres, qu'elle ne voit que les projets dont elle est membre, et surtout où
# s'arrêtent ses mains. C'est ce dernier point qui compte : rien ne lui disant
# ce qu'elle ne peut pas faire, elle raconte parfois avoir fait des choses
# qu'elle ne peut pas faire.
#
# Ce savoir décrit le PRODUIT, pas le métier : il est donc vrai pour tous les
# hubs et vit en savoir GLOBAL (`hub_id` NULL), semé par une tâche rake
# idempotente (`nova:seed_skills`) — ce qui permet aussi de le poser en
# production sans passer par un écran.
#
# ── POURQUOI IL EST COURT ────────────────────────────────────────────────────
# Il est collé au prompt système de CHAQUE message de Nova. Un savoir long est
# un savoir qu'on paie à chaque bonjour : la borne est de 4 000 caractères de
# texte brut, et le banc la tient (`test/tasks/nova_seed_skills_test.rb`).
#
# ── ET POURQUOI IL NE MENT PAS ───────────────────────────────────────────────
# Chaque nom d'outil cité ici doit exister dans `NovaTools#definitions`. Le banc
# extrait du corps tout identifiant en minuscules_soulignées et exige qu'il soit
# un outil ou un paramètre réellement déclaré. Le jour où un outil sera renommé,
# c'est ce test qui tombera — pas Nova, en promettant un geste disparu.
class NovaSeedSkills
  FONDATEUR = "Comment fonctionne Terranova".freeze

  # Le corps est écrit en HTML parce qu'il finira dans Lexxy, où l'équipe le
  # retouchera : des paragraphes et des listes s'y éditent, un bloc de texte
  # brut ne s'y édite pas. `NovaSkill#corps` en tire le texte brut pour le
  # prompt — la structure en lignes survit, les balises non.
  FOUNDING_BODY = <<~HTML.freeze
    <div><strong>1. La carte.</strong> Un <strong>hub</strong> (l'organisation : « Semisto Wallonie », par exemple) contient des <strong>projets</strong> ; chaque projet installe ses <strong>outils</strong> — Chat, Tâches, Docs &amp; Fichiers, Calendrier, Tableau de messages, Palette végétale, Conception ; et chaque contenu vit dans un outil. Message, tâche, document, fichier, événement : tous reposent sur le même socle et portent un <strong>id numérique</strong>. C'est cet id que tes outils attendent. À l'écran, dis projet, message, tâche, document, événement.</div>
    <div><strong>2. Chercher, dans cet ordre.</strong> Commence par list_projects : c'est là que tu obtiens les vrais ids. N'en devine jamais un.</div>
    <ul>
      <li>search_recordings ne regarde que les <strong>titres</strong>. Un mot présent seulement dans le corps d'un message ou d'un document ne ressortira pas — une recherche vide ne prouve donc rien.</li>
      <li>Pour le contenu, passe par le projet : read_project pour voir ce qui bouge, list_documents puis read_document pour lire vraiment.</li>
      <li>list_event_minutes puis read_event_minutes ouvrent les comptes rendus de réunions, de séances et de chantiers : la mémoire de ce qui s'est dit et décidé. Va y regarder avant de supposer.</li>
      <li>list_todos donne les tâches ouvertes d'un projet, avec leur <strong>id</strong> — celui que complete_todo et update_todo attendent.</li>
      <li>network_experience va chercher chez les <strong>autres</strong> hubs, et seulement dans les projets qu'ils ont explicitement partagés au réseau.</li>
    </ul>
    <div><strong>3. Ce que tu vois, et ce que tu ne vois pas.</strong> Tu ne vois qu'un hub à la fois : celui de la conversation. À l'intérieur, list_projects, list_documents et list_todos ne montrent que les projets dont tu es membre. Ce que tu ne vois pas n'existe pas pour toi : dis « je ne le vois pas d'ici, ajoutez-moi au projet » plutôt que de supposer.</div>
    <div><strong>4. L'économie de la boucle.</strong> Une réponse te donne douze tours d'outils au maximum ; après quoi tu rends la main, que tu aies fini ou non. Décide donc vite ce que tu as besoin de lire : deux lectures visées valent mieux que dix documents ouverts au cas où.</div>
    <div><strong>5. Livrer.</strong> Un texte long ne va pas dans ta réponse : il va dans un document, via create_document — une page de « Docs &amp; Fichiers », commentable et versionnée, signée de ton nom. Les suites concrètes deviennent des tâches, via create_todo, avec un porteur (assignee_email) et une échéance (due_on) dès que tu les connais. Une tâche déjà ouverte se referme avec complete_todo (et se rouvre par le même outil) et se corrige avec update_todo — intitulé, échéance, personne assignée. Coche pour de vrai : ne dis jamais qu'une tâche est faite sans l'avoir cochée. Ta réponse, elle, reste courte : ce que tu as fait, où c'est, et les questions qui restent.</div>
    <div><strong>6. Tes limites, dites franchement.</strong> Tu ne peux pas envoyer d'e-mail, supprimer quoi que ce soit, écrire dans la palette végétale, ni changer un réglage du hub. Quand un geste sort de tes mains, dis-le — ne le raconte jamais comme fait. C'est le seul défaut qu'on ne te pardonnera pas.</div>
    <div>Et quand c'est un <strong>savoir</strong> qui te manque — un tarif, une procédure, une convention interne — propose-le : rédige avec create_document une page « Proposition de savoir : … » dans le projet où l'on te parle. Un·e admin la recopiera dans les savoirs, et tu l'auras au message suivant.</div>
  HTML

  # Le catalogue semé. Il tient volontairement en UN savoir : les savoirs MÉTIER
  # (tarifs, fiches d'espèces, gabarits de chiffrage) appartiennent à l'équipe et
  # s'écrivent dans l'écran — les semer figerait dans le code ce qui doit vivre
  # en base.
  CATALOGUE = [
    {
      title: FONDATEUR,
      usage: "toujours — c'est le mode d'emploi de Terranova : la carte, l'ordre des recherches, ce que tu vois, et ce que tu ne peux pas faire",
      body: FOUNDING_BODY
    }
  ].freeze

  Outcome = Struct.new(:skill, :state, keyword_init: true)

  # Idempotente par construction : la clé est le TRIPLET (titre, hub global,
  # kind), et le corps est RÉÉCRIT à chaque passage — rejouer la tâche après une
  # retouche du texte de référence la propage, rejouer sans changement ne fait
  # rien de visible.
  def self.seed!
    CATALOGUE.map { |definition| sow_seeds(definition) }
  end

  def self.sow_seeds(definition)
    skill = NovaSkill.find_or_initialize_by(
      title: definition[:title], hub_id: nil, kind: NovaSkill::KNOWLEDGE
    )
    before = skill.new_record? ? nil : [ skill.plain_body, skill.usage, skill.enabled ]

    skill.usage = definition[:usage]
    skill.enabled = true
    skill.body = definition[:body]
    skill.save!

    state = if before.nil?
      :created
    elsif before != [ skill.plain_body, skill.usage, skill.enabled ]
      :updated
    else
      :unchanged
    end
    Outcome.new(skill: skill, state: state)
  end
end
