Rails.application.routes.draw do
  resource :measurement, only: :create do
    post :preview
  end
  # Authentication is handled exclusively through Devise + OmniAuth (Google, Apple)
  # and the magic-link flow below. The Apple/Google OAuth callbacks are verified by
  # the OmniAuth strategies (signature-checked); we no longer hand-roll any callback.
  devise_for :users, controllers: {
    omniauth_callbacks: "users/omniauth_callbacks",
    registrations: "users/registrations",
    passwords: "users/passwords"
  }, skip: [ :sessions ]

  devise_scope :user do
    # Devise's :sessions module is skipped in favour of the unified auth page,
    # but we keep the conventional Devise helper names so links/tests using
    # new_user_session_path / user_session_path still resolve.
    get    "/users/sign_in", to: "auth#unified", as: "new_user_session"
    # Custom password sign-in (adds remember-me handling on top of Devise)
    post   "/users/sign_in", to: "auth#sign_in", as: "user_session"
    delete "/users/sign_out", to: "auth#logout", as: "destroy_user_session"
    # OmniAuth redirects here when a provider errors (declined consent, bad
    # credentials). Without this route the person lands on a bare 404 instead
    # of the sign-in page with an explanation (Apple hit exactly that).
    get    "/users/auth/failure", to: "users/omniauth_callbacks#failure"
  end

  # Unified authentication page
  get "auth", to: "auth#unified"
  post "auth/email_check", to: "auth#email_check"

  # Magic Links
  post "magic_links", to: "magic_links#create"
  get "magic_links/:token", to: "magic_links#show", as: "magic_link"
  # A new account's link opens a confirmation page; its button posts here
  # (token in the body, never the path) and only then is the account created.
  post "magic_links/confirm", to: "magic_links#confirm", as: "confirm_magic_link"

  # Admin invitations: the claim link from the invite email.
  get "invitations/:token", to: "invitations#show", as: :invitation

  # Single root for all users
  root to: "home#index"

  # Public membership page (plans + the start-your-own-club pitch)
  get "membership", to: "home#membership"

  # Contact addresses (hello@ / support@ / partners@)
  get "contact", to: "home#contact"

  # The signed-in landing page (DashboardController): next tastings, what is
  # waiting on you, your societies. /account is the account page.
  get "dashboard", to: "dashboard#index", as: :dashboard

  # Account
  resource :first_tasting, path: "first-tasting", only: [ :show, :create ] do
    post :choose
  end

  get "account", to: "account#index"
  patch "account/profile", to: "account#update_profile"
  patch "account/tags", to: "account#update_tags"
  patch "account/avatar", to: "account#upload_avatar"
  delete "account/remove_avatar", to: "account#remove_avatar"
  patch "account/change_email", to: "account#request_email_change"
  get "account/verify_email/:token", to: "account#verify_email_change", as: "verify_email_change"
  patch "account/change_password", to: "account#change_password"
  post "account/shelf_items", to: "account/shelf_items#create", as: :account_shelf_items
  delete "account/shelf_items/:id", to: "account/shelf_items#destroy", as: :account_shelf_item

  # Subscriptions
  post "subscriptions/checkout", to: "subscriptions#create_checkout_session"
  post "subscriptions/portal", to: "subscriptions#portal"
  post "subscriptions/cancel", to: "subscriptions#cancel"
  post "subscriptions/pause", to: "subscriptions#pause"
  post "subscriptions/resume", to: "subscriptions#resume"
  post "subscriptions/change_plan", to: "subscriptions#change_plan"
  get "subscriptions/plans", to: "subscriptions#plans"

  # Stripe webhooks
  post "webhooks/stripe", to: "webhooks#stripe"

  # Invite links: joining via a valid token works for private societies too.
  get "invite/:token", to: "societies#join_by_invite", as: :society_invite
  # Signed in, the GET shows a one-button confirm page; this POST joins (B8, S12).
  post "invite/:token", to: "societies#accept_invite"
  # The link-preview card for an invite. Token-gated like the invite itself, so
  # a private chapter's name and logo never leak to someone guessing an id.
  get "invite/:token/card", to: "societies#invite_card", as: :society_invite_card

  # Societies
  resources :societies do
    member do
      post :join
      post :regenerate_invite
      delete :leave
      # The managers-only member ledger (joins/leaves/roles/invites).
      get :activity
    end

    # Events are now nested under societies
    resources :events do
      # Society admins/the organizer hand the night to a member (the Host);
      # managers + the host set which deck the night runs (optional).
      member { patch :assign_host; patch :assign_deck; get :deck_options; get :host_options; get :mention_options }
      resources :event_rsvps, only: [ :create, :update, :destroy ]
    end
  end

  # Society member management (remove / change role) by society managers.
  resources :society_memberships, only: [ :update, :destroy ]

  # Email invitations into a society (create carries society_id; accept and
  # decline are the invitee's, from the notifications page).
  resources :society_invitations, only: [ :create ] do
    member { patch :accept; patch :decline }
  end

  # In-app notifications (the nav bell).
  resources :notifications, only: [ :index ]

  # Keep top-level event routes for existing functionality
  # but they should redirect to the society page
  resources :events, only: [ :show ] do
    member do
      get :tasting, controller: "tastings", action: :show
      patch :tasting, controller: "tastings", action: :update
      post :score, controller: "tastings", action: :score
      # The host marks a member going after answers have closed.
      post :door_guests, controller: "events/door_guests", action: :create
    end
    resources :event_rsvps, only: [ :create, :update, :destroy ]
    # The pour list (organizer/society admins manage it; everyone reads it).
    resources :event_bottles, only: [ :create, :update, :destroy ], module: :events
    # Event-tagged reviews; the bottle rides along as ?bottle_id=<slug>.
    resources :reviews, only: [ :new, :create ], module: :events
    # Table talk: society members' comments, open until a week after the night.
    resources :comments, only: [ :create, :destroy ], module: :events
  end

  # Admin panel
  namespace :admin do
    resources :pour_matches, only: [ :index, :update ]
    get "dashboard", to: "dashboard#index"
    # Finished deck packages (.zip): "Upload a package" creates a new draft;
    # "Replace with a package" updates that one deck in place.
    resources :deck_packages, only: [ :new, :create ]
    resources :presentations do
      collection { post :import }
      member { post :publish; post :unpublish; post :render_slides }
      # "What the customer sees" on the Listing tab: the deck page's top,
      # takeaways, story teaser and extra sections, rendered from the typed
      # (unsaved) fields. Collection for a deck not created yet.
      post :preview, on: :collection
      post :preview, on: :member
      resource :package, only: [ :new, :create ], controller: "deck_packages"
      # "Open" on the deck page: one of the deck's files by slot name (a
      # whitelist in the controller), for any admin, whoever owns the deck.
      get "files/:slot", to: "presentation_files#show", as: :file
      # The deck's pour list, linked to catalog bottles (Phase 3 deck ties).
    end
    resources :users, only: [ :index, :show, :edit, :update ] do
      # Admin-role changes are a dedicated, guarded action, never part of the
      # general user update (same rule as credits: no mass-assignment path).
      member { patch :update_role; post :resend_invitation }
    end
    # Invite a new member: creates the account and emails the claim link.
    resources :invitations, only: [ :new, :create ]
    resources :subscriptions, only: [ :index, :edit, :update ] do
      member do
        post :cancel
        post :pause
        post :resume
      end
    end
    post "create_subscription", to: "subscriptions#create_subscription"
    resources :credits, only: [ :index ] do
      collection do
        post :bulk_add
        post :grant_monthly
        get :transactions
      end
      member do
        get :adjust
        post :adjust
      end
    end
    resources :activities, only: [ :index, :show ]
    # The deck-news list (read-only): counts and the active addresses.
    get "mailing_list", to: "mailing_list#index"

    # Bottles moderation
    resources :bottles, only: [ :index, :show, :edit, :update ] do
      # Likely duplicate pairs across the catalog.
      collection { get :duplicates }
      member do
        patch :check_catalog
        patch :pin_image
        delete :unpin_image
        # Merge another bottle (?other=<slug>) into this one: GET shows what
        # will move, POST does it. Full admins only.
        get :merge, action: :confirm_merge
        post :merge
      end
      resources :photos, only: :update, module: :bottles
      resources :aliases, only: [ :create, :destroy ], module: :bottles
      resources :reviews, only: [ :destroy ], module: :bottles do
        member { delete :destroy_image }
      end
      resources :edits, only: [ :destroy ], module: :bottles do
        member { post :apply }
      end
    end

    # Moderation queue: open review reports + pending bottle-edit proposals.
    get "moderation", to: "moderation#index"
    resources :review_reports, only: [] do
      member { post :dismiss }
    end

    # Analytics routes
    get "analytics/downloads", to: "analytics#downloads", as: "downloads_analytics"
    get "analytics/presentations/:id/downloads", to: "analytics#presentation_downloads", as: "presentation_downloads_analytics"
    get "analytics/reviews", to: "analytics#reviews", as: "reviews_analytics"

    root to: "dashboard#index"
  end

  # Presentations. All purchasing goes through the nested purchases controller —
  # a single flow for credit, paid (Stripe checkout), and free decks.
  resources :presentations, only: [ :index, :show ] do
    member { get :present }
    # Deck reviews: stars + short text from owners/attendees (model-gated).
    resources :deck_reviews, only: [ :create, :update, :destroy ], controller: "presentations/reviews"
    resources :purchases, only: [ :new, :create ], controller: "presentations/purchases"
    resources :downloads, only: [], controller: "presentations/downloads" do
      collection do
        get :sneak_peek
        get :full_presentation
        get :speaker_notes
        get :outline
        get :recommendations
        # Tasting scorecards (owner-gated): the deck's custom one if uploaded,
        # and the standard blank card, always included as a fallback.
        get :scorecard
        get :blank_scorecard
        # Extras (supplemental_materials), owner-gated, by attachment id.
        get "supplemental/:attachment_id", action: :supplemental, as: :supplemental
      end
    end
  end

  # Profiles
  resources :profiles, only: [ :show ]

  # Favorites
  resources :favorites, only: [ :create, :destroy ]

  # Review votes (thumbs-up only)
  resources :review_votes, only: [ :create, :destroy ]

  # Bottles
  resources :bottles, only: [ :show, :new, :create ], param: :id do
    collection do
      get :search
      # "Fill in" suggestions for the add-a-bottle form, from the hidden
      # reference list (JSON, signed-in only). Never bottles, never linked.
      get :reference
    end
    # "Did you mean" answered yes: pick this bottle instead of adding a new one.
    member { post :use }
    resources :reviews, only: [ :new, :create ], module: :bottles
    resources :photos, only: :create, module: :bottles
    resources :edits, only: [ :new, :create ], module: :bottles
    # A society's verdict on this bottle: every individual card behind the
    # aggregate. Public societies only (the action re-checks).
    get "verdicts/:society_id", to: "bottles#verdict", as: :verdict, on: :member
  end
  # The review section: /reviews is the public library page (search +
  # latest tastings); individual bottles live at /bottles/:slug.
  resources :reviews, only: [ :index, :show, :edit, :update, :destroy ] do
    collection { get :search; get :start }
    # Flag a review (text or photos) for admin attention. Post-moderation:
    # content stays public until an admin acts on the report.
    resource :report, only: [ :create ], module: :reviews
  end

  # One-click RSVP from event emails (signed token carries user + event).
  # The GET only shows a one-button confirm page (mail scanners follow links);
  # the POST records the answer (B8, S12).
  get "email_rsvps/:status", to: "email_rsvps#show", as: :email_rsvp
  post "email_rsvps/:status", to: "email_rsvps#create"

  # One-click "stop event emails" (signed token, no session; B15). The
  # List-Unsubscribe-Post header points mail clients at the POST.
  get "event_mute", to: "event_mutes#show", as: :event_mute
  post "event_mute", to: "event_mutes#create"

  # "Tell me when a new deck is published" (DeckNewsController): the form, a
  # confirm link whose page POSTs (token in the body, never acted on by a
  # GET), and a signed unsubscribe link, also the List-Unsubscribe-Post target.
  post "deck_news", to: "deck_news#create", as: :deck_news
  get "deck_news/confirm/:token", to: "deck_news#confirmation", as: :deck_news_confirmation
  post "deck_news/confirm", to: "deck_news#confirm", as: :confirm_deck_news
  get "deck_news/unsubscribe", to: "deck_news#unsubscribe", as: :deck_news_unsubscribe
  post "deck_news/unsubscribe", to: "deck_news#remove"

  # SEO: the sitemap (public pages only; the veil rules hold).
  get "sitemap.xml", to: "sitemaps#show", format: :xml

  # Health check
  get "health" => "application#health"
  get "up" => "rails/health#show", as: :rails_health_check

  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  # root "posts#index"
end
