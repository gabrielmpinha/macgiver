(() => {
    const request = __MACGIVER_REQUEST__;
    const media = Array.from(document.querySelectorAll("video, audio"))
        .filter(element => element.readyState > 0 && !element.ended && element.currentSrc)
        .sort((left, right) => Number(left.paused) - Number(right.paused) ||
            Number(right.currentTime > 0) - Number(left.currentTime > 0))[0];
    if (!media) return "";

    const identity = location.href + "|" + media.currentSrc;
    if (request.identity && request.identity !== identity) return "";

    switch (request.command) {
    case "playPause":
        if (media.paused) media.play().catch(() => {});
        else media.pause();
        break;
    case "seek":
        if (!Number.isFinite(request.position) || !Number.isFinite(media.duration)) return "";
        media.currentTime = Math.min(media.duration, Math.max(0, request.position));
        break;
    case "previous":
    case "next": {
        const button = document.querySelector(request.command === "previous"
            ? ".ytp-prev-button:not([aria-disabled='true'])"
            : ".ytp-next-button:not([aria-disabled='true'])");
        if (!button || button.hidden) return "";
        button.click();
        break;
    }
    }

    const metadata = navigator.mediaSession?.metadata;
    const pageImage = document.querySelector('meta[property="og:image"]')?.content;
    const onYouTube = location.hostname === "youtube.com" || location.hostname.endsWith(".youtube.com");
    const videoID = onYouTube && new URL(location.href).searchParams?.get("v");
    const thumbnail = videoID && /^[a-zA-Z0-9_-]{11}$/.test(videoID)
        ? "https://i.ytimg.com/vi/" + videoID + "/hqdefault.jpg"
        : "";
    const artwork = metadata?.artwork?.find(entry => entry.src)?.src || thumbnail || pageImage || media.poster || "";
    let artworkURL;
    try { artworkURL = artwork ? new URL(artwork, location.href).href : null; }
    catch { artworkURL = null; }

    return JSON.stringify({
        identity,
        title: (metadata?.title || document.title || "").slice(0, 300),
        subtitle: (metadata?.artist || location.hostname || "").slice(0, 200),
        artworkURL,
        elapsed: media.currentTime,
        duration: Number.isFinite(media.duration) && media.duration > 0 ? media.duration : null,
        isPlaying: !media.paused
    });
})()
