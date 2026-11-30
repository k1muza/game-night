// Google Cast transport for the quest display (Custom Web Receiver).
//
// Loaded after the Cast Application Framework (CAF) receiver SDK and before
// display.js; tool/build_cast_receiver.dart assembles the hosted page from
// assets/quest/web. The phone pushes the same public state the browser
// display polls for, on one custom namespace:
//   phone -> TV  {type:'state', rev, state}   current public game state
//   phone -> TV  {type:'ended'}               the host stopped casting
//   TV -> phone  {type:'sync'}                please resend the state
// Anything else is ignored. The TV never receives card content.
(function () {
  'use strict';
  var NS = 'urn:x-cast:com.gamenight.quest';
  // Brief phone hiccups (screen lock, Wi-Fi roam) stay invisible.
  var GRACE_MS = 4000;
  // With no phone connected for this long, close and return the TV to idle.
  var ABANDON_MS = 10 * 60 * 1000;

  var framework = window.cast && window.cast.framework;
  if (!framework) return; // not on a Cast device: display.js falls back to HTTP

  var context = framework.CastReceiverContext.getInstance();
  var on = null;
  var graceTimer = null, abandonTimer = null;

  function senders() {
    try { return context.getSenders().length; } catch (e) { return 0; }
  }

  function connected() {
    clearTimeout(graceTimer); graceTimer = null;
    clearTimeout(abandonTimer); abandonTimer = null;
    if (on) on.connection(true);
  }

  function maybeLost() {
    if (senders() > 0 || graceTimer) return;
    graceTimer = setTimeout(function () {
      graceTimer = null;
      if (senders() > 0) return;
      if (on) on.connection(false);
      clearTimeout(abandonTimer);
      abandonTimer = setTimeout(function () {
        if (senders() === 0) context.stop();
      }, ABANDON_MS);
    }, GRACE_MS);
  }

  function onMessage(event) {
    var msg = event.data;
    if (typeof msg === 'string') { try { msg = JSON.parse(msg); } catch (e) { return; } }
    if (!msg || typeof msg !== 'object' || !on) return;
    if (msg.type === 'state' && msg.state && typeof msg.state === 'object' &&
        typeof msg.state.status === 'string') {
      connected();
      on.state(msg.state);
    } else if (msg.type === 'ended') {
      on.ended('The host stopped casting the quest map.');
    }
  }

  window.questTransport = {
    start: function (handlers) {
      on = handlers;
      var types = framework.system.EventType;
      context.addCustomMessageListener(NS, onMessage);
      context.addEventListener(types.SENDER_CONNECTED, function (event) {
        connected();
        // A phone that joins (or rejoins) sends its state; ask anyway so a
        // receiver that restarted catches up straight away.
        try { context.sendCustomMessage(NS, event.senderId, { type: 'sync' }); } catch (e) { /* sender left */ }
      });
      context.addEventListener(types.SENDER_DISCONNECTED, maybeLost);

      var options = new framework.CastReceiverOptions();
      options.customNamespaces = {};
      options.customNamespaces[NS] = framework.system.MessageType.JSON;
      options.disableIdleTimeout = true; // no media plays; stay up while used
      options.skipPlayersLoad = true;    // no media players needed
      options.statusText = 'Game Night quest map';
      context.start(options);
    }
  };
})();
