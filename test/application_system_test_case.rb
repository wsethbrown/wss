require "test_helper"
require_relative "support/system_test_timeline"
require_relative "support/stale_node_retry"
require_relative "support/chrome_storage_reset"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # No back/forward cache in the test browser. In CI a page reached by a full
  # navigation straight after a Turbo visit sometimes received none of the
  # clicks WebDriver sent it: six over five seconds, with no pointerdown ever
  # reaching the page, while scripts and element lookups on it worked. The
  # page left behind goes into Chrome's back/forward cache at that moment, and
  # the suspicion is that the driver's input stays attached to it. Unproven;
  # AccountNavigationTest#click_tab reports if clicks are still lost.
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ] do |options|
    options.add_argument("--disable-features=BackForwardCache")
  end

  # On failure, prints the browser-side timeline (loads, paints, Turbo, clicks)
  # and saves it beside the failure screenshot. See the module for details.
  include SystemTestTimeline

  # A test must not end while its page still has a request in flight.
  #
  # After each test Capybara navigates to about:blank and clears the cookies.
  # A response that arrives after that still sets its cookies, because the
  # server already sent them: a Save still in flight when a test ended put
  # the admin's session cookie back, so the NEXT test started signed in and
  # /auth redirected away from the sign-in form (CI run 45069677419;
  # reproduced with --seed 7423 and 1090). Turbo marks a form submission and
  # a page visit with aria-busy="true", and the deck page's customer preview
  # marks its own requests the same way, so waiting for no aria-busy here lets
  # every such response land before the reset. It fails the test, naming the
  # cause, if the page is still busy after Capybara's wait.
  #
  # before_teardown, not a teardown block: Rails resets the Capybara session
  # in after_teardown before teardown blocks run, which would be too late.
  def before_teardown
    if page.driver.is_a?(Capybara::Selenium::Driver) && page.current_url.to_s.start_with?("http")
      assert_no_selector "[aria-busy='true']", visible: :all, wait: Capybara.default_max_wait_time
    end
  ensure
    super
  end

  # Every sign-in helper starts here: the sign-in page, signed out. If the
  # browser is still signed in from an earlier test, /auth redirects away and
  # this says so instead of failing later on a missing field.
  def visit_sign_in_page
    visit auth_path
    assert_current_path auth_path, ignore_query: true
  end

  # Start every test signed out. Capybara clears cookies when a test ends and
  # then leaves the page, in that order; a response still in flight from the
  # finished test (a save, a live preview) can set the session cookie again in
  # between, and the next test opens /auth already signed in and is redirected.
  # Seen as "Unable to find field magic-link-email" with the browser on "/".
  # By the time the next test's setup runs the browser is on about:blank with
  # nothing in flight, so clearing here is final.
  setup do
    browser = page.driver.browser
    browser.execute_cdp("Network.clearBrowserCookies") if browser.respond_to?(:execute_cdp)
    # One browser serves the whole run, so a window an earlier test resized
    # and did not put back (the homepage frame's phone-width tests) would
    # reach this one: at 500px the nav hides "Sign out" and sign-in helpers fail.
    browser.manage.window.resize_to(1400, 1400)
  end

  # Waits until Turbo has finished the current visit: <html aria-busy> is cleared
  # and no view transition is running. Call it before `visit` when the previous
  # step was a Turbo form submit or link, so the test does not navigate away
  # from a page that is still mid-visit.
  def wait_for_turbo_visit
    assert_no_selector "html[aria-busy='true']"
    assert_no_selector "html:active-view-transition"
  end
end
