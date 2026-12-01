require "application_system_test_case"

# Calendrier de projet (art. 1120) — modales : clic sur un événement → détails ;
# clic sur une case vide → composer prérempli ; création aboutie depuis la modale.
# Vérifie aussi le CENTRAGE du <dialog> (gotcha preflight Tailwind qui tue
# margin:auto → la modale se colle en haut à gauche).
#
# ⚠️ FLAKINESS RÉSIDUELLE CONNUE (~35-40 %) — cause racine identifiée, non
# corrigeable au niveau du test. Diagnostic instrumenté (2026-07-10) :
#   Selenium + headless Chrome LÂCHENT par intermittence un input synthétique
#   (clic ET frappe/Échap) : la commande WebDriver renvoie « succès » mais AUCUN
#   événement DOM n'est produit. Preuves côté navigateur : un clic sur un élément
#   présent/dimensionné/au premier plan ne déclenche ni pointerdown ni click (→
#   Turbo ne navigue pas la frame, la modale ne s'ouvre pas) ; `fill_in` place le
#   focus sur le champ titre (focusin observé) mais les frappes ne produisent
#   aucun keydown (→ titre vide). Le drop est corrélé à la MISE EN VEILLE du
#   renderer entre deux commandes : un `sleep` avant l'interaction rend l'échec
#   quasi systématique (≈100 %), des pings execute_script serrés le réduisent.
#   Pistes ÉLIMINÉES (mesurées, sans effet ou aggravantes) : flags Chrome
#   anti-backgrounding (--disable-renderer-backgrounding, …), CDP
#   Emulation.setFocusEmulationEnabled, settle rAF, sleep fixe, retry-until-effect
#   (le clic « rejoué » churne la modale et casse la saisie/Échap). Le clavier
#   (frappe titre, Échap, soumission) résiste à toutes les mitigations test.
#   → CORRECTIF RÉEL (hors périmètre de ce fichier) : migrer le driver de ces
#     system tests vers Ferrum/Cuprite (dispatch d'input via CDP, fiable) OU
#     exécuter en Chrome headful. Voir le message de diagnostic de la PR.
#
# `view: "calendar"` sur les visites du calendrier : #580 a renversé le défaut de
# l'outil — il s'ouvre sur l'AGENDA, comme le vrai Basecamp (VISUAL-SPEC.md §12), et
# la grille se demande. Ces tests mesurent la grille ; ils la nomment désormais.
class ScheduleModalsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  # showModal() déplace le focus vers le premier focusable du <dialog> de façon
  # asynchrone : interagir avant fait perdre les frappes. À appeler après
  # l'assertion [open], avant toute saisie.
  def wait_for_dialog_focus(timeout: ATTENTE_SERVEUR)
    deadline = Time.now + timeout
    until page.evaluate_script("!!(document.activeElement && document.activeElement.closest('dialog[open]'))")
      raise "le focus n'est jamais entré dans le <dialog> ouvert" if Time.now > deadline
      sleep 0.1
    end
  end

  # Le <dialog> doit être centré (ni collé à gauche, ni en haut) — preuve que
  # `.tn-modal { margin:auto }` bat le reset preflight.
  def assert_dialog_centered(testid)
    rect = page.evaluate_script(<<~JS)
      (() => {
        const d = document.querySelector('[data-testid=#{testid}]');
        const r = d.getBoundingClientRect();
        return { left: r.left, right: r.right, top: r.top, vw: window.innerWidth };
      })()
    JS
    assert rect["left"] > 60, "modale collée à gauche (left=#{rect['left']}) — centrage KO"
    assert (rect["vw"] - rect["right"]) > 60, "modale collée à droite — centrage KO"
    assert rect["top"] > 10, "modale collée en haut (top=#{rect['top']}) — centrage KO"
  end
end
