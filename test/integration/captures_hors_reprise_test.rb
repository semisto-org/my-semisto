require "test_helper"
require "tmpdir"
require "garde_capture_puis_script"

# #1350 — LA PORTE : le motif « capture puis script » ne revient pas à la main
# dans `test/system/`.
#
# #1344 l'a retiré des helpers partagés ; #1350 l'a retiré des 52 sites où les
# bancs le recopiaient. Sans porte, il revient au premier banc écrit — le geste
# est naturel à écrire et son défaut ne se voit qu'une fois sur vingt, la nuit,
# sous charge, dans un échec qui accuse le mauvais fichier.
#
# La logique vit dans `lib/garde_capture_puis_script.rb` et s'éprouve ici sur des
# FIXTURES écrites à la volée — un banc qui ne se prouverait que sur le dépôt
# propre ne dirait jamais s'il sait rougir.
class CapturesHorsRepriseTest < ActiveSupport::TestCase
  # ── Le dépôt lui-même ───────────────────────────────────────────────────────

  test "aucun banc ne passe un nœud capturé à execute_script hors reprise" do
    verdict = GardeCapturePuisScript.verdict(racine: Rails.root.to_s)
    assert_nil verdict, verdict.to_s
  end

  # ── Ce que la porte REFUSE, et ce qu'elle en dit ────────────────────────────

  test "un nœud capturé puis passé à un script fait rougir, et le message dit quoi faire" do
    verdict = verdict_pour(<<~RUBY)
      class FautifTest < ApplicationSystemTestCase
        test "le motif" do
          bouton = find("[data-testid=x]")
          assert_selector "[data-testid=y]"
          page.execute_script("arguments[0].click()", bouton)
        end
      end
    RUBY

    assert_not_nil verdict, "la porte doit rougir sur une capture consommée deux instructions plus loin"
    assert_match(/`bouton` est capturé ligne 3/, verdict, "elle doit NOMMER la variable et la ligne de capture")
    assert_match(/passé à un script ligne 5/, verdict, "…et la ligne de l'usage")
    assert_match(/QUOI FAIRE/, verdict, "un compte sans geste laisse chercher")
    assert_match(/js_click/, verdict, "elle doit proposer le helper du socle quand le geste s'y réduit")
    assert_match(/sur_le_noeud_vivant!/, verdict, "…et la reprise partagée sinon")
    assert_match(/EXCEPTIONS/, verdict, "…et la porte de sortie, pour les cas où le rejeu est impossible")
  end

  test "le .native d'un nœud capturé compte comme le nœud" do
    verdict = verdict_pour(<<~RUBY)
      class FautifNativeTest < ApplicationSystemTestCase
        test "le motif" do
          champ = find("[data-testid=x]")
          assert_selector "[data-testid=y]"
          page.execute_script("arguments[0].value = 'a'", champ.native)
        end
      end
    RUBY

    assert_not_nil verdict
    assert_match(/`champ`/, verdict)
  end

  # ── Ce que la porte LAISSE PASSER, et pourquoi ──────────────────────────────

  test "un script qui ne reçoit que des chaînes et des nombres ne dit rien de périmable" do
    assert_nil verdict_pour(<<~RUBY)
      class SansNoeudTest < ApplicationSystemTestCase
        test "sans nœud" do
          selecteur = "[data-testid=x]"
          assert_selector selecteur
          page.execute_script("document.querySelector(arguments[0]).click()", selecteur, 3)
        end
      end
    RUBY
  end

  test "un nœud capturé et consommé dans la MÊME expression ne laisse pas de fenêtre" do
    assert_nil verdict_pour(<<~RUBY)
      class EnLigneTest < ApplicationSystemTestCase
        test "en ligne" do
          page.execute_script("arguments[0].click()", find("[data-testid=x]"))
        end
      end
    RUBY
  end

  test "une capture et son usage sous sur_le_noeud_vivant! sont la reprise, pas le défaut" do
    assert_nil verdict_pour(<<~RUBY)
      class SousRepriseTest < ApplicationSystemTestCase
        test "sous reprise" do
          sur_le_noeud_vivant!("le geste") do
            bouton = find("[data-testid=x]")
            page.execute_script("arguments[0].click()", bouton)
          end
        end
      end
    RUBY
  end

  # C'est le piège d'une lecture par expression régulière : `el` est capturé dans
  # UNE méthode, et une AUTRE méthode reçoit un paramètre du même nom. Le second
  # `el` ne vient d'aucun `find` de sa portée — l'accuser serait un faux rouge, et
  # un faux rouge dans une porte finit toujours par la faire désarmer.
  test "un paramètre de méthode qui porte le nom d'une capture d'ailleurs n'est pas accusé" do
    verdict = verdict_pour(<<~RUBY)
      class PorteesTest < ApplicationSystemTestCase
        def cliquer_dans(ligne)
          sur_le_noeud_vivant!("le geste") do
            el = ligne.find("[data-testid=x]")
            page.execute_script("arguments[0].click()", el)
          end
        end

        def lire(el)
          page.evaluate_script("getComputedStyle(arguments[0]).color", el)
        end
      end
    RUBY

    assert_nil verdict, "le paramètre `el` de `lire` n'est pas la capture de `cliquer_dans`"
  end

  # Le contre-champ du test ci-dessus : dans UNE MÊME portée, deux lignes qui se
  # suivent suffisent — il y a un aller-retour WebDriver complet entre elles, et
  # c'est très exactement la fenêtre que #1344 a fermée dans les helpers.
  test "deux lignes qui se suivent dans la même portée suffisent à ouvrir la fenêtre" do
    verdict = verdict_pour(<<~RUBY)
      class PorteeUniqueTest < ApplicationSystemTestCase
        def cliquer_dans(ligne)
          el = ligne.find("[data-testid=x]")
          page.execute_script("arguments[0].click()", el)
        end
      end
    RUBY

    assert_match(/`el` est capturé ligne 3/, verdict.to_s)
  end

  # ── La liste d'exceptions : elle fait taire un site NOMMÉ, et lui seul ──────

  test "une entrée d'exception fait taire le site qu'elle nomme, et le retirer le réveille" do
    Dir.mktmpdir do |racine|
      ecrire!(racine, "expresse_test.rb", <<~RUBY)
        class ExpresseTest < ApplicationSystemTestCase
          test "le motif" do
            el = find("[data-testid=x]")
            assert_selector "[data-testid=y]"
            page.execute_script("arguments[0].click()", el)
          end
        end
      RUBY
      cle = "test/system/expresse_test.rb:5"

      assert_not_nil GardeCapturePuisScript.verdict(racine: racine),
                     "sans exception, le site doit faire rougir"
      assert_nil GardeCapturePuisScript.verdict(racine: racine, exceptions: { cle => "raison écrite" }),
                 "l'exception doit faire taire EXACTEMENT ce site"
      assert_not_nil GardeCapturePuisScript.verdict(racine: racine, exceptions: { "test/system/ailleurs_test.rb:9" => "autre" }),
                     "une exception qui vise ailleurs ne doit rien faire taire ici"
    end
  end

  test "toute exception de la liste livrée porte une raison écrite" do
    exceptions = GardeCapturePuisScript::EXCEPTIONS
    exceptions.each do |cle, raison|
      assert raison.to_s.strip.length > 30,
             "#{cle} : une exception sans raison écrite est un oubli, pas une exception"
    end
    # La liste est vide au terme de #1350 : le dire ici, c'est empêcher qu'on la
    # croie éprouvée par ce test alors qu'il n'aurait rien parcouru.
    assert_kind_of Hash, exceptions
  end

  private

  def verdict_pour(source)
    Dir.mktmpdir do |racine|
      ecrire!(racine, "fixture_test.rb", source)
      GardeCapturePuisScript.verdict(racine: racine)
    end
  end

  def ecrire!(racine, nom, source)
    dossier = File.join(racine, "test", "system")
    FileUtils.mkdir_p(dossier)
    File.write(File.join(dossier, nom), source)
  end
end
