module Demo
  # #893 — le RETRAIT des projets de démonstration, en un geste.
  #
  # C'est la moitié importante de cette fonctionnalité. Une démo qu'on ne peut
  # pas retirer proprement ne se joue pas en production : elle salit
  # définitivement le hub réel de Semisto. Le test qui porte l'issue est donc
  # celui-ci — compter avant, générer, retirer, et vérifier qu'on est revenu
  # exactement au point de départ.
  #
  # ── Ce qui part, et par quel chemin ──────────────────────────────────────────
  #
  #   • Le PROJET, et tout ce qui en descend par la spine : recordings (messages,
  #     tâches, documents, sessions, participants, heures), leurs commentaires,
  #     abonnements, boosts, mentions, signets, notifications, lectures,
  #     références croisées, « à suivre » et bulles — la déclaration
  #     `dependent: :destroy` de chaque association fait le travail, on ne la
  #     réécrit pas ici.
  #   • Les recordings à la CORBEILLE en font partie : la corbeille est un statut
  #     sur le recording, pas un ailleurs. Une démo retirée ne laisse donc rien à
  #     restaurer le lendemain.
  #   • Les projets eux-mêmes MIS à la corbeille (`status: "trashed"`) sont
  #     ramassés aussi — d'où l'absence de `.active` ci-dessous. Les oublier était
  #     le piège évident : on jette le projet de démo, on lance le retrait, et il
  #     reste.
  #   • Les CONTACTS de démonstration, dans un second temps : ils ne descendent
  #     d'aucun projet, et un faux contact oublié dans le CRM finit dans une
  #     newsletter. L'ordre compte — les `Participant` qui les référencent sont
  #     détruits avec leur projet, avant.
  #
  # ── Ce qui NE part pas, exprès ───────────────────────────────────────────────
  #
  #   • Les PÔLES (Academy, Design Lab) : ils préexistent au hub, la démo les
  #     emprunte. `Pole has_many :projects, dependent: :nullify` suffit.
  #   • Les comptes utilisateurs, leurs rôles et leurs droits : la démo n'y a
  #     jamais touché.
  #   • Les `NovaUsageEvent`, mis à `nil` plutôt que détruits — c'est déjà la
  #     règle de l'app (ISC-105 : on garde la trace d'une dépense).
  class Teardown
    Result = Struct.new(:projects, :recordings, :contacts, keyword_init: true)

    # Un projet de démonstration ne devrait JAMAIS porter de comptabilité. S'il
    # en porte, quelqu'un s'est trompé de projet, et détruire serait pire que
    # refuser : on effacerait une dépense réelle. On s'arrête et on le dit.
    Bloque = Class.new(StandardError)

    def initialize(hub:)
      @hub = hub
    end

    def projets = @hub.projects.demos

    def call(dry_run: false)
      targets = projets.to_a
      contacts = @hub.contacts.demos
      recordings = Recording.where(bucket_id: targets.map(&:id)).count

      verifier_comptabilite!(targets)

      result = Result.new(projects: targets.map(&:name), recordings: recordings, contacts: contacts.count)
      return result if dry_run

      targets.each do |project|
        # Les PARTICIPANTS d'abord, et pas par élégance : `participants` porte une
        # clé étrangère vers `participant_categories`, et les deux sont des
        # recordings FRÈRES sous la liste des participants. L'ordre de destruction
        # entre frères n'est pas garanti — détruire la catégorie avant ses inscrits
        # lève une violation de contrainte. Ce cas est arrivé au premier passage du
        # test de retrait ; il est fixé ici plutôt que laissé au hasard de l'ordre
        # des `id`.
        project.recordings.where(recordable_type: "Participant").destroy_all
        project.destroy!
      end
      contacts.find_each(&:destroy!)
      result
    end

    private

    def verifier_comptabilite!(targets)
      salis = targets.select { |p| p.expenses.exists? || p.revenues.exists? || p.expense_allocations.exists? }
      return if salis.empty?

      raise Bloque, "ces projets de démonstration portent de la comptabilité réelle, " \
                    "le retrait est refusé : #{salis.map(&:name).join(', ')}. " \
                    "Détacher les dépenses et recettes avant de relancer."
    end
  end
end
