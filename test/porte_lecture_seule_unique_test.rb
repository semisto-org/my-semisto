require "test_helper"

# ── #1204 — « ÉCRIVABLE ? » SE DEMANDE À UNE SEULE PORTE ─────────────────────
#
# La règle de #1170 est au modèle : `Project#writable_by?`. Les vues, elles, la
# CONSOMMENT par un seul point — `lecture_seule?` (helper de
# `ApplicationController`, adossé à `project_read_only?`, adossé à
# `writable_by?`). Une seule vérité, donc jamais de divergence silencieuse.
#
# Ce que ce banc interdit, c'est la façon dont cette unicité se perd d'habitude :
# une vue qui, plutôt que de poser la question, RECALCULE la réponse — « est-ce
# que `Current.user` est dans `project.members` ? ». Ce calcul-là paraît juste le
# jour où on l'écrit, et il se met à mentir au premier changement de doctrine :
# la nôtre a déjà bougé deux fois (ISC-236 amendé le 2026-09-03, puis le
# 2026-09-09). Une vue qui a sa propre opinion ne suivra pas la troisième.
#
# Il interdit aussi la SECONDE DÉFINITION : le jour où un helper redéclare
# `lecture_seule?` ou `project_read_only?`, deux réponses coexistent et rien ne
# dit laquelle un écran donné a reçue.
class PorteLectureSeuleUniqueTest < ActiveSupport::TestCase
  VUES = Rails.root.glob("app/views/**/*.erb").freeze
  RUBY_DE_VUE = Rails.root.glob("app/helpers/**/*.rb").freeze

  # Le nom de la porte, et le seul fichier qui a le droit de la définir.
  DEFINITIONS = /def\s+(lecture_seule\?|project_read_only\?)/
  PORTE = Rails.root.join("app/controllers/application_controller.rb")

  # LA QUESTION, posée autrement qu'à la porte. `writable_by?` et
  # `read_only_for?` sont les deux méthodes du modèle qui répondent EXACTEMENT ce
  # que `lecture_seule?` répond : une vue qui les appelle en direct ouvre un
  # second chemin — même réponse aujourd'hui, mais plus rien pour tenir les deux
  # d'accord le jour où la porte gagne une nuance (le bookmark en est déjà une).
  #
  # PÉRIMÈTRE ASSUMÉ : les scopes de LISTE (`accessible_to`, `readable_in_hub`,
  # `project_memberships`) ne sont PAS interdits ici. Ils répondent à une autre
  # question — « quelles choses lister ? », « qui est membre ? » —, ils vivent
  # déjà dans des vues d'annuaire et de destinations de déplacement, et les
  # confondre avec la porte ferait rougir du code juste.
  CALCULS_PARALLELES = [
    /writable_by\?/,
    /read_only_for\?/
  ].freeze

  # Les commentaires sont retirés avant la recherche : ce banc parle du CODE.
  # Sans ça, la ligne de commentaire qui explique « adossé à `writable_by?` » —
  # celle-là même qu'on veut voir dans les vues corrigées — les ferait rougir.
  COMMENTAIRE_ERB = /<%#.*?%>/m
  COMMENTAIRE_RUBY = /^\s*#.*$/

  test "la porte de la lecture seule n'est définie qu'à un seul endroit" do
    fichiers = Rails.root.glob("app/**/*.rb").reject { |f| f == PORTE }
    coupables = fichiers.select { |f| f.read.match?(DEFINITIONS) }

    assert_empty coupables.map { |f| f.relative_path_from(Rails.root).to_s },
                 "une seconde définition de la porte existe : il y aurait alors deux réponses à " \
                 "« ce projet est-il écrivable ? », et aucun moyen de savoir laquelle un écran a reçue. " \
                 "La porte vit dans #{PORTE.relative_path_from(Rails.root)} et nulle part ailleurs."
  end

  test "la porte s'adosse à Project#writable_by?, jamais à un calcul propre" do
    source = PORTE.read
    assert_match(/def project_read_only\?.*writable_by\?/m, source,
                 "`project_read_only?` doit CONSOMMER `Project#writable_by?` (#1170) : " \
                 "une porte de vue qui recalculerait l'accès pourrait diverger de la frontière du modèle")
  end

  test "aucune vue ne pose la question de l'écriture ailleurs qu'à la porte" do
    coupables = (VUES + RUBY_DE_VUE).filter_map do |fichier|
      contenu = fichier.read.gsub(COMMENTAIRE_ERB, "").gsub(COMMENTAIRE_RUBY, "")
      motif = CALCULS_PARALLELES.find { |m| contenu.match?(m) }
      next unless motif

      "#{fichier.relative_path_from(Rails.root)} (#{motif.source})"
    end

    assert_empty coupables,
                 "une vue (ou un helper de vue) interroge le modèle en direct au lieu de passer par la porte. " \
                 "La question s'écrit `lecture_seule?(cible)` — un seul appel, une seule vérité. " \
                 "Coupables :\n  " + coupables.join("\n  ")
  end
end
