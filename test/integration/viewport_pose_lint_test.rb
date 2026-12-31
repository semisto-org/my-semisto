require "test_helper"

# Le cliquet de LA POSE DU VIEWPORT — #1358.
#
# Quatre fois en un mois, le même défaut a coûté une nuit à quelqu'un : #1215
# (le plancher de ~500 px de la fenêtre Chrome, le dézoom « shrink to fit », le
# fragment sans `<meta name="viewport">`), #1225 (les 26 copies locales de
# `on_mobile`, rapatriées dans le socle), #1347 (le redimensionnement POSTÉ :
# `clientWidth` dit déjà la nouvelle largeur quand `scrollWidth` et `innerWidth`
# disent encore l'ancienne). À chaque fois, la parade a été écrite dans
# `ApplicationSystemTestCase` — et à chaque fois, des bancs ont continué de
# poser `Emulation.setDeviceMetricsOverride` à la main, donc SANS elle.
#
# #1358 a converti les douze derniers. Ce test est ce qui empêche le treizième :
# la parade ne vaut que si elle est le SEUL chemin. Un banc qui pose le viewport
# lui-même ne bénéficie d'aucune des quatre corrections, et il ne le dit pas —
# il rend juste, de temps en temps, un nombre qui n'est pas celui qu'il annonce.
#
# LE CHEMIN SANCTIONNÉ, selon ce qu'on veut :
#
#   on_mobile { |viewport| … }                   un bloc à 390 × 844, restauré
#   emulate_viewport!(l, h, dpr:, mobile:)        une pose impérative, vérifiée
#   restore_desktop_window!                le retour au bureau, attendu
#   screenshot_responsive / screenshot_fullpage  les captures aux deux largeurs
#
# `poser_viewport!` (la pose NUE, sans vérification ni barrière) reste réservée
# au socle et à `screenshot_viewport_test`, qui la remplace pour prouver que le
# garde-fou mord — c'est la raison d'être de la séparation pose / pose-vérifiée.
class ViewportPoseLintTest < ActiveSupport::TestCase
  # Les commandes CDP d'émulation de viewport. `set…` est celle qui porte la
  # bombe de #1347 ; `clear…` est l'autre moitié du geste — un banc qui la
  # tape lui-même court-circuite `restore_desktop_window!`, donc
  # l'ATTENTE du `resize` de retour, et laisse au test SUIVANT un navigateur en
  # plein milieu d'un changement de taille. C'est précisément l'état qui
  # traversait les tests avant #1347. `setPageScaleFactor` est le troisième
  # morceau : sans lui, Chrome dézoome pour faire tenir la page et le banc
  # mesure une largeur composée qui n'est pas celle qu'il annonce (#1215).
  COMMANDS = %w[
    setDeviceMetricsOverride
    clearDeviceMetricsOverride
    setPageScaleFactor
  ].freeze

  # Bancs autorisés à poser eux-mêmes, avec leur raison. Vide aujourd'hui, et
  # c'est le but : le socle n'est pas dans `test/system/`, et le banc qui garde
  # le socle (`screenshot_viewport_test`) passe par `poser_viewport!`, pas par
  # CDP en direct.
  EXCEPTIONS = {}.freeze

  # Un commentaire n'arrive à aucun navigateur. La leçon vient du cliquet voisin
  # (`single_stroke_lint_test`), qui avait compté une référence d'issue pour une
  # couleur : trois bancs CITENT `setDeviceMetricsOverride` dans leur note de
  # tête pour expliquer pourquoi ils ne l'appellent plus, et les compter serait
  # rendre le cliquet impossible à satisfaire.
  RUBY_COMMENT = /\A\s*#/

  def self.benches = Dir.glob(Rails.root.join("test/system/**/*.rb")).sort

  def code_single(path)
    File.readlines(path).reject { |row| row.match?(RUBY_COMMENT) }
  end

  def placements(path)
    code_single(path).each_with_index.filter_map do |row, i|
      command = COMMANDS.find { |c| row.include?(c) }
      "#{command} (l. ~#{i + 1})" if command
    end
  end

  test "aucun banc de test/system ne pose le viewport à la main" do
    offenders = self.class.benches.filter_map do |path|
      relative = path.sub("#{Rails.root}/", "")
      next if EXCEPTIONS.key?(relative)

      found = placements(path)
      "#{relative} — #{found.join(', ')}" unless found.empty?
    end

    assert_empty offenders, <<~MSG
      ces bancs posent le viewport eux-mêmes, hors du socle :
      #{offenders.join("\n")}

      Une pose à la main ne porte AUCUNE des quatre parades écrites dans
      `ApplicationSystemTestCase` :
        · #1215 — le plancher de ~500 px de la fenêtre Chrome, qui recadre en silence
        · #1215 — le dézoom « shrink to fit », qui compose un « 390 px » sur 667
        · #1215 — le fragment sans `<meta name="viewport">`, mis en page sur 980 px
        · #1347 — le redimensionnement POSTÉ : entre la pose et le `resize`,
                  `clientWidth` rend la NOUVELLE largeur pendant que `scrollWidth`
                  et `innerWidth` rendent encore l'ANCIENNE. Un banc qui mesure là
                  n'annonce pas une largeur de contenu : il annonce la largeur que
                  le test PRÉCÉDENT avait laissée à la fenêtre.

      Remède — le chemin sanctionné :
        en_mobile { |viewport| … }              un bloc à 390 × 844, rendu au bureau
        emuler_viewport!(l, h, dpr:, mobile:)   une pose impérative, vérifiée, attendue
        rendre_la_fenetre_au_desktop!           le retour au bureau, attendu lui aussi
        capturer_cadre! / screenshot_fullpage   une capture plus haute que le viewport,
                                                SANS rouvrir le viewport à la hauteur
                                                du document (la seconde pose est
                                                exactement la course qu'on retire)

      Si un banc a vraiment besoin de la pose NUE — c'est le cas de celui qui
      garde le socle — il passe par `poser_viewport!` et s'inscrit dans
      `EXCEPTIONS` avec sa raison écrite.
    MSG
  end

  test "un appel cité en commentaire ne compte pas, un appel réel compte" do
    # Le garde-fou écarte quelque chose AUJOURD'HUI (trois bancs citent la
    # commande dans leur note de tête), mais il vaut mieux le prouver sur une
    # source fabriquée que de le déduire d'un compte : c'est la définition
    # qu'on protège ici, pas l'état du corpus.
    factory = Rails.root.join("tmp", "viewport_pose_lint_#{Process.pid}_#{rand(1 << 24)}.rb")
    FileUtils.mkdir_p(factory.dirname)
    File.write(factory, <<~RUBY)
      # Avant #1358, ce banc écrivait `Emulation.setDeviceMetricsOverride` ici même.
      def en_390
        en_mobile { oui }
      end
    RUBY

    assert_empty placements(factory.to_s),
      "la commande citée en commentaire est encore comptée : la neutralisation Ruby a lâché"

    File.write(factory, <<~RUBY)
      def en_390
        page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390)
      end
    RUBY

    assert_equal [ "setDeviceMetricsOverride (l. ~2)" ], placements(factory.to_s),
      "un appel RÉEL n'est pas attrapé — le cliquet ne garde rien"
  ensure
    FileUtils.rm_f(factory)
  end
end
