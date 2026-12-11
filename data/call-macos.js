"use strict";

let peer;
let microphone;
let speaker;
const reportState = state => webkit.messageHandlers.parlaCall.postMessage(state);

async function startCall(ice, offer) {
    const iceServers = JSON.parse(ice).map(({urls, username, credential}) => ({
        urls, username: username ?? undefined, credential: credential ?? undefined,
    }));
    peer = new RTCPeerConnection({iceServers, bundlePolicy: "max-bundle"});
    peer.onconnectionstatechange = () => reportState(peer.connectionState);
    peer.ontrack = ({track}) => {
        if (track.kind !== "audio") return;
        speaker = document.createElement("audio");
        speaker.srcObject = new MediaStream([track]);
        speaker.play().catch(() => reportState("failed"));
    };

    if (offer !== null) {
        await peer.setRemoteDescription({type: "offer", sdp: offer});
        for (const transceiver of peer.getTransceivers()) {
            if (transceiver.receiver.track.kind === "video")
                transceiver.direction = "inactive";
        }
    }

    const stream = await navigator.mediaDevices.getUserMedia({audio: true});
    if (peer.signalingState === "closed") {
        stream.getTracks().forEach(track => track.stop());
        return null;
    }
    microphone = stream.getAudioTracks()[0];
    microphone.onended = () => reportState("failed");
    microphone.enabled = false;
    peer.addTrack(microphone, stream);

    const description = offer === null ? await peer.createOffer() : await peer.createAnswer();
    await peer.setLocalDescription(description);
    await new Promise(resolve => {
        const finish = () => {
            clearTimeout(timeout);
            peer.removeEventListener("icegatheringstatechange", check);
            resolve();
        };
        const check = () => {
            if (peer.iceGatheringState === "complete") finish();
        };
        const timeout = setTimeout(finish, 8000);
        peer.addEventListener("icegatheringstatechange", check);
        check();
    });
    return peer.localDescription.sdp;
}

function stopCall() {
    microphone?.stop();
    peer?.close();
    if (speaker) speaker.srcObject = null;
}
