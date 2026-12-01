import { Controller } from "@hotwired/stimulus"

// Les listes de tâches du pad « Mes notes » — « Personal notes just for you »
// (page 5 de Basecamp) : le pad porte des cases à cocher dans le texte.
//
// Le bundle Lexxy 0.9.28 embarque le NŒUD « check » de Lexical au complet
// (ListItemNode.__checked, toggleChecked, rendu li[role="checkbox"]
// aria-checked, import DOM des task-lists) mais n'expose NI la commande
// d'insertion NI le clic qui coche. Ce contrôleur comble exactement ces deux
// trous, sans rien réimplémenter du nœud :
//
//   1. il enregistre la commande `insertCheckList` sur l'éditeur — celle que le
//      bouton de la barre dispatch par `data-command`, comme tous les autres ;
//   2. il intercepte le clic sur la case (le retrait gauche du li) et bascule
//      `__checked` via l'API du nœud.
//
// La persistance est GRATUITE derrière : toute mutation resérialise la valeur,
// l'élément émet `lexxy:change`, et l'auto-save du pad (notes_pad_controller)
// fait le reste — le HTML enregistré porte aria-checked, que l'import DOM relit
// à l'ouverture suivante.
//
// Même import dynamique gardé que le pad et le chat (612 Ko hors bootstrap, un
// échec ne coûte que l'éditeur). La promesse est mémorisée par CE module ; le
// navigateur, lui, ne charge « lexxy » qu'une fois pour tous.
let lexxy = null

// La case vit dans le retrait gauche du li (1.75rem — voir notes_pad.css) : un
// clic dans cette bande coche, un clic sur le texte pose le curseur.
const LARGEUR_ZONE_CASE = 28

export default class extends Controller {
  connect() {
    lexxy ||= import("lexxy").catch((erreur) => {
      lexxy = null
      console.error("[notes] Lexxy n'a pas pu être chargé — les tâches restent inertes", erreur)
    })

    this.teardowns = []
    this.editeursCables = new WeakSet()

    // Deux chemins vers le câblage, car `lexxy:initialize` part dans un
    // requestAnimationFrame — jamais garanti (onglet en arrière-plan, navigateur
    // headless). L'écoute couvre les renaissances Turbo ; l'appel direct couvre
    // le premier chargement : la promotion de l'élément est SYNCHRONE à
    // l'évaluation du module, donc dès l'import résolu, `.editor` existe.
    this.onInitialize = (event) => this.#cabler(event.target)
    this.element.addEventListener("lexxy:initialize", this.onInitialize)

    this.onClick = (event) => this.#basculerAuClic(event)
    this.element.addEventListener("click", this.onClick)

    this.#cablerDesQuePossible()
  }

  disconnect() {
    this.element.removeEventListener("lexxy:initialize", this.onInitialize)
    this.element.removeEventListener("click", this.onClick)
    this.teardowns.forEach((teardown) => teardown())
    this.teardowns = []
  }

  async #cablerDesQuePossible() {
    const module = await lexxy
    if (!module) return

    // Le module DIFFÈRE sa définition (`setTimeout(defineElements, 0)`) : à la
    // résolution de l'import, l'élément n'est pas encore promu. On attend la
    // définition, puis on laisse à la promotion le peu de temps qu'elle demande
    // — borné : au pire, l'écoute de `lexxy:initialize` reste notre filet.
    await customElements.whenDefined("lexxy-editor")
    for (let essai = 0; essai < 20 && this.element.isConnected; essai++) {
      const editorElement = this.element.querySelector("lexxy-editor")
      if (editorElement?.editor) return this.#cabler(editorElement)
      await new Promise((resolve) => setTimeout(resolve, 50))
    }
  }

  async #cabler(editorElement) {
    const module = await lexxy
    if (!module) return

    // Turbo recrée l'éditeur interne à chaque reconnexion : on câble par
    // INSTANCE d'éditeur, jamais deux fois la même.
    const { editor, contents } = editorElement
    if (!editor || this.editeursCables.has(editor)) return
    this.editeursCables.add(editor)

    this.Lexical = module.Lexical

    // L'import HTML de lexxy 0.9.28 PERD l'état coché (mesuré : un corps avec
    // aria-checked="true" ressort aria-checked="false" après un aller-retour
    // import → sérialisation, alors que la bascule en direct tient). On répare
    // à la source : à chaque naissance de l'éditeur, on relit le HTML qu'il
    // vient d'importer et on repose les coches sur les nœuds.
    this.#reappliquerLesCoches(editorElement)

    // La commande du bouton de la barre. Même bascule que leurs deux listes
    // (CommandDispatcher#dispatchInsertUnorderedList) : déjà en liste de
    // tâches → paragraphes ; en liste d'un autre type → conversion sur place ;
    // hors liste → une liste naît puis prend le type « check ».
    this.teardowns.push(editor.registerCommand("insertCheckList", () => {
      const liste = this.#listeCourante()
      if (liste && liste.getListType() === "check") {
        contents.applyParagraphFormat()
      } else if (liste) {
        liste.setListType("check")
      } else {
        contents.applyUnorderedListFormat()
        this.#listeCourante()?.setListType("check")
      }
      return true
    }, 0))

    // L'état enfoncé du bouton — la barre de Lexxy ne connaît que ses listes.
    this.teardowns.push(editor.registerUpdateListener(({ editorState }) => {
      editorState.read(() => {
        const liste = this.#listeCourante()
        this.#marquerBouton(Boolean(liste && liste.getListType() === "check"))
      })
    }))
  }

  // Le clic sur la case. Le bundle ne livre pas le registerCheckList de
  // Lexical : on refait son geste — repérer le li[role="checkbox"], ne réagir
  // que dans la bande de la case, basculer par l'API du nœud.
  #basculerAuClic(event) {
    if (!this.Lexical) return

    const li = event.target.closest('li[role="checkbox"]')
    if (!li) return

    const editorElement = this.element.querySelector("lexxy-editor")
    const editor = editorElement?.editor
    if (!editor || !editorElement.contains(li)) return

    const distance = event.clientX - li.getBoundingClientRect().left
    if (distance > LARGEUR_ZONE_CASE) return

    event.preventDefault()
    editor.update(() => {
      const noeud = this.Lexical.$getNearestNodeFromDOMNode(li)
      if (noeud && typeof noeud.toggleChecked === "function") noeud.toggleChecked()
    })
  }

  // Repose l'état coché depuis le HTML source de l'éditeur — la même source
  // que son propre chargement (`valueBeforeDisconnect` après un aller-retour
  // Turbo, l'attribut `value` sinon). L'alignement se fait par ORDRE de
  // document : l'import préserve l'ordre et le nombre des items (mesuré) ; au
  // moindre écart de structure on ne touche à rien.
  #reappliquerLesCoches(editorElement) {
    const html = editorElement.valueBeforeDisconnect || editorElement.getAttribute("value")
    if (!html || !html.includes("aria-checked")) return

    const attendues = Array.from(
      new DOMParser().parseFromString(html, "text/html").querySelectorAll("li[aria-checked]")
    ).map((li) => li.getAttribute("aria-checked") === "true")
    if (!attendues.some(Boolean)) return

    editorElement.editor.update(() => {
      const items = this.#itemsDeCases()
      if (items.length !== attendues.length) return

      items.forEach((item, i) => {
        if (Boolean(item.getChecked()) !== attendues[i]) item.setChecked(attendues[i])
      })
    })
  }

  // Les items à case du document, en ordre : un listitem (porteur de
  // toggleChecked) dont la liste est de type « check » — en excluant les
  // porteurs de sous-liste, qui n'ont pas de case (ni ici ni dans le HTML).
  #itemsDeCases() {
    const items = []
    const visiter = (noeud) => {
      if (typeof noeud.toggleChecked === "function") {
        const parent = noeud.getParent()
        const premier = noeud.getFirstChild && noeud.getFirstChild()
        const porteSousListe = premier && typeof premier.getListType === "function"
        if (parent && typeof parent.getListType === "function" &&
            parent.getListType() === "check" && !porteSousListe) items.push(noeud)
      }
      if (typeof noeud.getChildren === "function") noeud.getChildren().forEach(visiter)
    }
    visiter(this.Lexical.$getRoot())
    return items
  }

  // La liste qui contient la sélection — à appeler DANS un update/read Lexical.
  // Duck-typing assumé : le bundle n'exporte pas $isListNode, mais seul un
  // ListNode porte getListType.
  #listeCourante() {
    const selection = this.Lexical.$getSelection()
    if (!this.Lexical.$isRangeSelection(selection)) return null

    let noeud = selection.anchor.getNode()
    while (noeud && typeof noeud.getListType !== "function") noeud = noeud.getParent()
    return noeud
  }

  #marquerBouton(enfonce) {
    const bouton = this.element.querySelector('[name="check-list"]')
    if (bouton && bouton.getAttribute("aria-pressed") !== String(enfonce)) {
      bouton.setAttribute("aria-pressed", String(enfonce))
    }
  }
}
