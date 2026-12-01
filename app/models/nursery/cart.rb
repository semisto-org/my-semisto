module Nursery
  # P.2 — panier SERVEUR d'un membre (jamais de localStorage). Member-scopé et
  # cross-hub : il peut agréger des lots de plusieurs pépinières du réseau
  # (consolidation multi-pépinières — §4 Q5). Un seul panier par membre
  # (`for` = find_or_create idempotent). Au checkout, il se transforme en
  # Nursery::Order (via MySemisto::NurseryCheckout) puis se vide.
  class Cart < ApplicationRecord
    self.table_name = "nursery_carts"

    belongs_to :member
    scope_regime :member # ISC-204 — donnée member-scopée (My Semisto)
    has_many :cart_items, class_name: "Nursery::CartItem", dependent: :destroy, inverse_of: :cart

    # Le panier du membre (créé à la volée). Idempotent, sûr en concurrence via
    # l'index unique member_id (le rescue rejoue le SELECT si une course a gagné).
    def self.for(member)
      find_or_create_by!(member_id: member.id)
    rescue ActiveRecord::RecordNotUnique
      find_by!(member_id: member.id)
    end

    # Ajoute un lot au panier : incrémente la ligne existante ou en crée une,
    # borné (1–200 et cap au stock des sites platform, cf. CartItem). Renvoie la
    # ligne (valide ? à vérifier par l'appelant).
    def add(stock_batch, quantity = 1)
      item = cart_items.find_or_initialize_by(stock_batch_id: stock_batch.id)
      # Un enregistrement NEUF porte déjà le défaut DB (quantity: 1) — on repart de
      # 0 pour lui, et de la quantité existante pour une ligne déjà au panier.
      base = item.persisted? ? item.quantity.to_i : 0
      item.quantity = base + quantity.to_i
      item.save
      item
    end

    # FIXE la quantité d'un lot au panier (steppers du catalogue/fiche — commande en
    # masse SANS quitter la liste). `quantity <= 0` retire la ligne. Renvoie la ligne
    # (persistée à la quantité CAPÉE au stock, cf. CartItem ; ou marquée détruite si
    # retirée). UX-plumbing sur le panier volatil — pas de changement du domaine de
    # commande (checkout/réservation inchangés).
    def set(stock_batch, quantity)
      quantity = quantity.to_i
      if quantity <= 0
        cart_items.where(stock_batch_id: stock_batch.id).destroy_all
        # Ligne NEUVE non persistée (quantité 0) : simple porteur de valeur pour le
        # stepper qui repasse à l'état « Ajouter » (jamais sauvegardée).
        return cart_items.build(stock_batch: stock_batch, quantity: 0)
      end
      item = cart_items.find_or_initialize_by(stock_batch_id: stock_batch.id)
      item.quantity = quantity
      item.save
      item
    end

    # Quantité déjà au panier pour un lot donné (0 si absent).
    def quantity_for(stock_batch_id) = cart_items.where(stock_batch_id: stock_batch_id).pick(:quantity).to_i

    # Total au panier pour le GROUPE (variété-sinon-espèce) d'un lot — tous ses
    # lots (multi-sites/formats) confondus. Alimente le badge « X au panier » de la
    # ligne du catalogue, rafraîchi live après un pas de stepper sur N'IMPORTE quel
    # lot du groupe (y compris depuis la modale de détail).
    def group_quantity(stock_batch)
      # Même régime que le catalogue (réseau Semisto) : les frères considérés sont
      # ceux réellement au catalogue membre — jamais un lot partenaire.
      siblings = Nursery::StockBatch.in_member_catalog
        .where(species_id: stock_batch.species_id)
      siblings = stock_batch.variety_id ? siblings.where(variety_id: stock_batch.variety_id) : siblings.where(variety_id: nil)
      cart_items.where(stock_batch_id: siblings.select(:id)).sum(:quantity)
    end

    # Carte { stock_batch_id => quantité } — reflète l'état du panier sur le catalogue
    # et la fiche en UNE requête (pas de N+1 sur les steppers).
    def quantities_by_batch = cart_items.pluck(:stock_batch_id, :quantity).to_h

    def empty? = cart_items.empty?

    # Nombre de PLANTS (badge de nav) — somme des quantités.
    def plant_count = cart_items.sum(:quantity)

    # Nombre de lignes distinctes (« 3 formats »).
    def line_count = cart_items.size

    def total_cents = cart_items.to_a.sum(&:total_cents)
    def total_euros = total_cents / 100.0
  end
end
