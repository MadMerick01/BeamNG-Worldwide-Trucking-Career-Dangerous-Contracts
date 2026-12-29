/* global angular */
// Merick 500 Rider: shows where the Merick 500's (invisible) rider has put their weight, from the electrics merick500Ride.lua sets.
// The dot moves up when the rider leans forward, down when they lean back, and sideways with them. A big ring means
// standing, a small one sitting. By MadMerick.
angular.module('beamng.apps').directive('merick500Rider', ['StreamsManager', function (StreamsManager) {
  return {
    template:
      '<div style="width:100%;height:100%;background:rgba(15,18,24,0.72);border-radius:8px;color:#fff;' +
      'font-family:sans-serif;font-size:12px;box-sizing:border-box;padding:6px;text-align:center;">' +
      '<div class="mxr-title" style="font-weight:bold;letter-spacing:1px;">RIDER</div>' +
      '<svg viewBox="-60 -60 120 120" style="width:120px;height:120px;display:block;margin:4px auto;">' +
      '<rect x="-56" y="-56" width="112" height="112" rx="10" fill="none" stroke="rgba(255,255,255,0.25)"/>' +
      '<line x1="0" y1="-56" x2="0" y2="56" stroke="rgba(255,255,255,0.18)"/>' +
      '<line x1="-56" y1="0" x2="56" y2="0" stroke="rgba(255,255,255,0.18)"/>' +
      '<path d="M0,-46 L-6,-36 L6,-36 Z" fill="rgba(255,255,255,0.45)"/>' +
      '<rect x="-5" y="-30" width="10" height="60" rx="5" fill="rgba(255,255,255,0.12)"/>' +
      '<circle class="mxr-ring" cx="0" cy="0" r="12" fill="rgba(230,40,30,0.35)" stroke="#e8281e" stroke-width="3"/>' +
      '<circle class="mxr-dot" cx="0" cy="0" r="4" fill="#fff"/>' +
      '</svg>' +
      '<div class="mxr-pose" style="font-weight:bold;">-</div>' +
      '<div class="mxr-help" style="opacity:0.75;">-</div>' +
      '</div>',
    replace: true,
    restrict: 'EA',
    link: function (scope, element) {
      var streams = ['electrics']
      StreamsManager.add(streams)
      scope.$on('$destroy', function () { StreamsManager.remove(streams) })
      var el = element[0]
      var ring = el.querySelector('.mxr-ring')
      var dot = el.querySelector('.mxr-dot')
      var pose = el.querySelector('.mxr-pose')
      var help = el.querySelector('.mxr-help')
      var HELP = ['Realistic', 'Assisted', 'Arcade']
      scope.$on('streamsUpdate', function (event, data) {
        var e = data && data.electrics
        if (!e || e.mx_rstand === undefined) {
          el.style.opacity = 0.4
          pose.textContent = 'Ride the Merick 500'
          help.textContent = ''
          return
        }
        el.style.opacity = 1
        var x = Math.max(-1, Math.min(1, e.mx_rside || 0)) * 40
        var y = -Math.max(-1, Math.min(1, e.mx_rfore || 0)) * 40
        var stand = Math.max(0, Math.min(1, e.mx_rstand || 0))
        var r = 9 + 9 * stand
        ring.setAttribute('cx', x); ring.setAttribute('cy', y); ring.setAttribute('r', r)
        dot.setAttribute('cx', x); dot.setAttribute('cy', y)
        var words = e.mx_crashed ? 'Crashed' : (stand > 0.5 ? 'Standing' : 'Sitting')
        if (!e.mx_crashed && e.mx_air) words += ', in the air'
        pose.textContent = words
        help.textContent = 'Help: ' + (HELP[Math.round(e.mx_help || 0)] || '-') + ' (Shift+N)'
      })
    }
  }
}])
