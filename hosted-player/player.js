"use strict";

const parameters = new URLSearchParams(window.location.hash.slice(1));
const videoIds = parameters.getAll("v");

if (videoIds.length === 1 && /^[A-Za-z0-9_-]{11}$/.test(videoIds[0])) {
  const frame = document.createElement("iframe");
  frame.title = "YouTube video player";
  frame.src = "https://www.youtube.com/embed/" + videoIds[0];
  frame.referrerPolicy = "strict-origin-when-cross-origin";
  frame.allow = "encrypted-media; picture-in-picture";
  frame.allowFullscreen = true;
  document.getElementById("player").replaceChildren(frame);
}
