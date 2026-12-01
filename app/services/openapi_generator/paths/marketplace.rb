class OpenapiGenerator
  module Paths
    # 2026-10-29 — la marketplace des membres en lecture (étape 4). Publier,
    # demander, accepter et confirmer « Reçu » restent des gestes du membre
    # dans My Semisto. Routé dans `config/routes.rb` (namespace api/v1).
    module Marketplace
      AMOUNTS = "price_semos_cents is in centi-Semos (100 = 1 Semos), donation_cents in euro cents (a donation to " \
                "Semisto, never to the seller). A rental is priced per day (per_day).".freeze

      def self.paths
        {
          "/marketplace/listings" => {
            "get" => { "summary" => "The members' marketplace of the token's hub, newest first, as members see it in My " \
                                    "Semisto: products, services and rentals linked to the food forest. Published listings " \
                                    "only, or the bearer's own in every status with mine=true. q searches title, " \
                                    "description, place and author (every word, accents ignored); kind, pay (semos|donation) " \
                                    "and validated=true filter. validated says a moderator checked it. limit (default 50, " \
                                    "max 100) and offset page it; total counts them all. 403 not_a_member for an account " \
                                    "without a member record. Publishing stays a member gesture in My Semisto. #{AMOUNTS}",
                       "parameters" => [ query("q"), query("kind", enum: MarketplaceListing::KINDS),
                                         query("pay", enum: MarketplaceOrder::PAYMENT_KINDS),
                                         query("validated", type: "boolean"), query("mine", type: "boolean"),
                                         query("limit", type: "integer"), query("offset", type: "integer") ] }
          },
          "/marketplace/listings/{id}" => {
            "get" => { "summary" => "One listing (published, or the bearer's own): the list fields plus description_html, " \
                                    "description_text, photos_count, withdrawal_reason (author only) and, for a rental, " \
                                    "booked_periods (accepted or received rentals from today: starts_on, ends_on). " \
                                    "404 otherwise. #{AMOUNTS}" }
          },
          "/my/marketplace/orders" => {
            "get" => { "summary" => "The bearer's marketplace exchanges in the token's hub, newest first (max 200): role " \
                                    "(buyer|seller), listing, the other member, quantity (days for a rental, with starts_on " \
                                    "and ends_on), payment_kind (semos|donation), amount_cents, messages and the dates of " \
                                    "each step. status (requested|accepted|refused|received|cancelled, or open for the first " \
                                    "two) and role filter. The seller accepts first; Semos move (semos_entry_id) or the " \
                                    "donation is paid online when the buyer confirms « Reçu » in My Semisto.",
                       "parameters" => [ query("status", enum: MarketplaceOrder::STATUSES + %w[open]),
                                         query("role", enum: %w[buyer seller]) ] }
          },
          "/my/marketplace/orders/{id}" => {
            "get" => { "summary" => "One of the bearer's marketplace exchanges (404 if the bearer is neither buyer nor seller)." }
          }
        }
      end

      def self.schemas
        int = { "type" => "integer" }
        str = { "type" => "string" }
        nstr = { "type" => "string", "nullable" => true }
        person = { "type" => "object", "properties" => { "id" => int, "name" => str } }
        date = { "type" => "string", "format" => "date", "nullable" => true }
        time = { "type" => "string", "format" => "date-time", "nullable" => true }
        {
          "MarketplaceListing" => {
            "type" => "object",
            "properties" => {
              "id" => int, "kind" => { "type" => "string", "enum" => MarketplaceListing::KINDS }, "title" => str,
              "status" => { "type" => "string", "enum" => MarketplaceListing::STATUSES },
              "price_semos_cents" => { "type" => "integer", "nullable" => true, "description" => "centi-Semos, paid member to member" },
              "donation_cents" => { "type" => "integer", "nullable" => true, "description" => "euro cents, a donation to Semisto" },
              "unit" => nstr, "per_day" => { "type" => "boolean" }, "stock" => { "type" => "integer", "nullable" => true },
              "location_kind" => { "type" => "string", "enum" => MarketplaceListing::LOCATION_KINDS }, "location" => nstr,
              "validated" => { "type" => "boolean" }, "validated_at" => time, "published_at" => time,
              "author" => person, "mine" => { "type" => "boolean" }, "url" => str,
              "description_html" => str, "description_text" => str, "photos_count" => int, "withdrawal_reason" => nstr,
              "booked_periods" => { "type" => "array", "nullable" => true, "items" => {
                "type" => "object", "properties" => { "starts_on" => date, "ends_on" => date } } }
            }
          },
          "MarketplaceOrder" => {
            "type" => "object",
            "properties" => {
              "id" => int, "status" => { "type" => "string", "enum" => MarketplaceOrder::STATUSES },
              "role" => { "type" => "string", "enum" => %w[buyer seller] },
              "listing" => { "type" => "object", "properties" => { "id" => int, "title" => str, "kind" => str } },
              "buyer" => person, "seller" => person, "quantity" => int, "starts_on" => date, "ends_on" => date,
              "payment_kind" => { "type" => "string", "enum" => MarketplaceOrder::PAYMENT_KINDS }, "amount_cents" => int,
              "message" => nstr, "seller_note" => nstr, "created_at" => time, "accepted_at" => time,
              "refused_at" => time, "received_at" => time, "cancelled_at" => time,
              "semos_entry_id" => { "type" => "integer", "nullable" => true }, "url" => str
            }
          }
        }
      end

      def self.query(name, type: "string", required: false, **schema)
        { "name" => name, "in" => "query", "required" => required, "schema" => { "type" => type, **schema } }
      end
    end
  end
end
