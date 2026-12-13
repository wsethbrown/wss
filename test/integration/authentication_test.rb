require "test_helper"

class AuthenticationTest < ActionDispatch::IntegrationTest
  def setup
    @user = create_test_user
  end

  test "user can sign in with email and password" do
    post user_session_path, params: {
      user: {
        email: @user.email,
        password: "password"
      }
    }

    assert_redirected_to dashboard_path
    follow_redirect!
    assert_response :success
  end

  test "user can sign out" do
    sign_in @user
    get dashboard_path

    delete destroy_user_session_path

    assert_redirected_to root_path
    follow_redirect!
    assert_response :success
  end

  test "user registration creates new account" do
    post user_registration_path, params: {
      user: {
        email: "newuser@example.com",
        password: "password123",
        password_confirmation: "password123",
        first_name: "New",
        last_name: "User"
      }
    }

    assert_redirected_to dashboard_path
    assert User.exists?(email: "newuser@example.com")
  end

  test "google oauth button is present" do
    get auth_path

    assert_response :success
    # OmniAuth initiation must be POST (omniauth-rails_csrf_protection), so the
    # control is a button_to form, not an <a> link.
    assert_select "form[action*='/users/auth/google_oauth2'] button", /Continue with Google/
  end

  test "apple oauth button appears only when Apple Sign In is configured" do
    get auth_path
    assert_response :success

    if Devise.omniauth_configs.key?(:apple)
      assert_select "form[action*='/users/auth/apple']"
    else
      # Apple is gated on real credentials; when unconfigured the button is hidden
      # rather than linking to a broken/insecure endpoint.
      assert_select "form[action*='/users/auth/apple']", count: 0
    end
  end

  test "unauthenticated user is redirected when accessing dashboard" do
    get dashboard_path

    assert_response :redirect
    assert_redirected_to new_user_session_path
  end

  test "authenticated user can access dashboard" do
    post user_session_path, params: {
      user: {
        email: @user.email,
        password: "password"
      }
    }
    follow_redirect!

    # /dashboard is its own page now (finding 3); the account page is /account.
    assert_response :success
    assert_select "h2", "Your next tastings"
    get account_path
    assert_select "h1", "Account"
    assert_select "h2", "Profile"
  end

  test "failed authentication shows error" do
    post user_session_path, params: {
      user: {
        email: @user.email,
        password: "wrongpassword"
      }
    }

    assert_response :unprocessable_entity
    assert_select "[role=alert]", text: /Incorrect email or password/
    assert_select "#magic-link-email[form=signin-form][value=?]", @user.email
    assert_select "#password-signin:not([hidden])"
    assert_select "#magic-link-form[hidden]"
    assert_not_includes response.body, "wrongpassword"
  end

  test "auth page shows correct navigation" do
    get auth_path

    assert_response :success
    assert_select "h1", "Sign in"
    assert_select "a[href=?]", auth_path(mode: "join"), text: "Join the Society"
    assert_select "#magic-link-email[form=email-form][autocomplete=username]"
    # The password path hides behind one toggle; the old Sign In / Sign Up
    # tabs are gone (email-first branching, owner-requested July 2026).
    assert_select "button", "Use a password instead"
    # OAuth controls are POST forms (CSRF-protected), not links. Apple only
    # renders when configured, so it is asserted in its own dedicated test.
    assert_select "form[action*='/users/auth/google_oauth2'] button", /Continue with Google/
  end

  test "joining has its own heading and keeps the return destination" do
    get auth_path(return_to: reviews_path)
    get auth_path(mode: "join")
    assert_select "h1", "Join the Society"
    assert_select "#email-form input[name=return_to][value=?]", reviews_path
    assert_select "form#signup-form[action=?]", user_registration_path
  end

  test "failed password registration keeps the right form and retains the name" do
    post user_registration_path, params: { user: { email: "test.signup@example.com", first_name: "New",
      last_name: "Member", password: "password123", password_confirmation: "different" } }
    assert_response :unprocessable_entity
    assert_select "#magic-link-email[form=signup-form][value=?]", "test.signup@example.com"
    assert_select "#password-signup:not([hidden]) [role=alert]"
    assert_select "#user_first_name[value=New]"
    assert_not_includes response.body, "password123"
  end

  test "forgot password requests a reset and lets a passwordless user set one" do
    get new_user_password_path
    assert_select "form[action=?]", user_password_path
    assert_select "form[action=?]", magic_links_path, count: 0
    @user.update_column(:password_set_manually, false)
    post user_password_path, params: { user: { email: @user.email } }
    assert @user.reload.reset_password_token.present?
    token = @user.send_reset_password_instructions
    get edit_user_password_path(reset_password_token: token)
    assert_select "input[autocomplete=new-password]", count: 2
    put user_password_path, params: { user: { reset_password_token: token, password: "reset-test-123", password_confirmation: "reset-test-123" } }
    assert @user.reload.has_password?
    assert @user.valid_password?("reset-test-123")
  end

  test "the account page shows user profile information after sign-in" do
    post user_session_path, params: {
      user: {
        email: @user.email,
        password: "password"
      }
    }
    follow_redirect!
    assert_response :success
    get account_path # the profile lives on the account page, not the dashboard

    assert_response :success
    assert_select "input[value=?]", @user.first_name
    assert_select "input[value=?]", @user.last_name
    # Email is display-only on the profile (changing it goes through the
    # separate re-verification flow), so it renders as text, not an input.
    assert_match @user.email, response.body
  end
end
