package com.frostbyte.wrt.vpn;

/** JNI entry points for the bundled Hev tun2socks engine. */
public final class Tun2SocksBridge {
    private Tun2SocksBridge() {}

    static {
        System.loadLibrary("hev-socks5-tunnel");
    }

    public static native boolean TProxyStartService(String configPath, int tunFd);
    public static native boolean TProxyStopService();
    public static native boolean TProxyIsRunning();
    public static native long[] TProxyGetStats();
}
