// Input that shows someone is at the dashboard. A tab can stay focused for hours on a desk nobody sits at;
// without this, a reply in the conversation left open on screen would never ring.
const ACTIVITY_EVENTS = [
  'mousemove',
  'mousedown',
  'keydown',
  'wheel',
  'scroll',
  'touchstart',
];

export class WindowVisibilityHelper {
  constructor() {
    this.isVisible = true;
    this.lastActivityAt = Date.now();
    this.initializeEvent();
  }

  initializeEvent = () => {
    window.addEventListener('blur', () => {
      this.isVisible = false;
    });
    window.addEventListener('focus', () => {
      this.isVisible = true;
      this.markActive();
    });
    ACTIVITY_EVENTS.forEach(event =>
      document.addEventListener(event, this.markActive, {
        capture: true,
        passive: true,
      })
    );
  };

  markActive = () => {
    this.lastActivityAt = Date.now();
  };

  isWindowVisible() {
    return !document.hidden && this.isVisible;
  }

  // No mouse, keyboard, scroll or touch input for at least `ms`.
  isUserIdle(ms) {
    return Date.now() - this.lastActivityAt >= ms;
  }
}

export default new WindowVisibilityHelper();
