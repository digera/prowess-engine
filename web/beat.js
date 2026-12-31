// A clock that goes on when nobody looks. A page that is hidden gets no more pictures to draw, and its own timers are slowed to one a second;
// those of a worker are not. If the host's world stood still, it would stand still for everybody.
setInterval(() => postMessage(0), 16); // ms
