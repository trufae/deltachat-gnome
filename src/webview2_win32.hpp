#pragma once

#include <WebView2.h>
#include <glib.h>

#include <atomic>
#include <cstring>
#include <functional>
#include <string>
#include <utility>

namespace ParlaWebView2 {

inline std::wstring
utf8_to_wide (const char *text)
{
    if (text == nullptr)
        return {};
    glong length = 0;
    gunichar2 *value = g_utf8_to_utf16 (text, -1, nullptr, &length, nullptr);
    if (value == nullptr)
        return {};
    std::wstring result (reinterpret_cast<wchar_t *> (value),
                         static_cast<size_t> (length));
    g_free (value);
    return result;
}

inline std::string
wide_to_utf8 (LPCWSTR text)
{
    if (text == nullptr)
        return {};
    glong length = 0;
    gchar *value = g_utf16_to_utf8 (
        reinterpret_cast<const gunichar2 *> (text), -1,
        nullptr, &length, nullptr);
    if (value == nullptr)
        return {};
    std::string result (value, static_cast<size_t> (length));
    g_free (value);
    return result;
}

inline HRESULT
copy_wide (const std::wstring &source, LPWSTR *value)
{
    if (value == nullptr)
        return E_POINTER;
    if (source.empty ()) {
        *value = nullptr;
        return S_OK;
    }
    size_t bytes = (source.size () + 1) * sizeof (wchar_t);
    *value = static_cast<LPWSTR> (CoTaskMemAlloc (bytes));
    if (*value == nullptr)
        return E_OUTOFMEMORY;
    std::memcpy (*value, source.c_str (), bytes);
    return S_OK;
}

class EnvironmentOptions final : public ICoreWebView2EnvironmentOptions {
public:
    explicit EnvironmentOptions (std::wstring arguments)
        : arguments_ (std::move (arguments)) {}

    HRESULT STDMETHODCALLTYPE QueryInterface (REFIID iid, void **object) override
    {
        if (object == nullptr)
            return E_POINTER;
        *object = nullptr;
        if (!InlineIsEqualGUID (iid, IID_IUnknown)
            && !InlineIsEqualGUID (iid, IID_ICoreWebView2EnvironmentOptions))
            return E_NOINTERFACE;
        *object = static_cast<ICoreWebView2EnvironmentOptions *> (this);
        AddRef ();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef () override { return ++refs_; }
    ULONG STDMETHODCALLTYPE Release () override
    {
        ULONG refs = --refs_;
        if (refs == 0)
            delete this;
        return refs;
    }
    HRESULT STDMETHODCALLTYPE get_AdditionalBrowserArguments (LPWSTR *value) override
    { return copy_wide (arguments_, value); }
    HRESULT STDMETHODCALLTYPE put_AdditionalBrowserArguments (LPCWSTR value) override
    { arguments_ = value != nullptr ? value : L""; return S_OK; }
    HRESULT STDMETHODCALLTYPE get_Language (LPWSTR *value) override
    { return copy_wide ({}, value); }
    HRESULT STDMETHODCALLTYPE put_Language (LPCWSTR) override { return S_OK; }
    HRESULT STDMETHODCALLTYPE get_TargetCompatibleBrowserVersion (LPWSTR *value) override
    { return copy_wide (target_version_, value); }
    HRESULT STDMETHODCALLTYPE put_TargetCompatibleBrowserVersion (LPCWSTR value) override
    { target_version_ = value != nullptr ? value : PARLA_WEBVIEW2_TARGET_VERSION; return S_OK; }
    HRESULT STDMETHODCALLTYPE get_AllowSingleSignOnUsingOSPrimaryAccount (
        BOOL *value) override
    {
        if (value == nullptr)
            return E_POINTER;
        *value = FALSE;
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE put_AllowSingleSignOnUsingOSPrimaryAccount (
        BOOL) override
    { return S_OK; }

private:
    ~EnvironmentOptions () = default;
    std::atomic<ULONG> refs_ { 1 };
    std::wstring arguments_;
    std::wstring target_version_ = PARLA_WEBVIEW2_TARGET_VERSION;
};

/* All WebView2 callbacks are one-method COM interfaces. This generic wrapper
 * holds the callable until the asynchronous completion or event is released. */
template<typename Interface, typename... Args>
class Callback final : public Interface {
public:
    Callback (const IID &iid, std::function<HRESULT (Args...)> function)
        : iid_ (iid), function_ (std::move (function)) {}

    HRESULT STDMETHODCALLTYPE QueryInterface (REFIID iid, void **object) override
    {
        if (object == nullptr)
            return E_POINTER;
        *object = nullptr;
        if (!InlineIsEqualGUID (iid, IID_IUnknown)
            && !InlineIsEqualGUID (iid, iid_))
            return E_NOINTERFACE;
        *object = static_cast<Interface *> (this);
        AddRef ();
        return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef () override { return ++refs_; }
    ULONG STDMETHODCALLTYPE Release () override
    {
        ULONG refs = --refs_;
        if (refs == 0)
            delete this;
        return refs;
    }
    HRESULT STDMETHODCALLTYPE Invoke (Args... args) override
    { return function_ (args...); }

private:
    ~Callback () = default;
    const IID &iid_;
    std::function<HRESULT (Args...)> function_;
    std::atomic<ULONG> refs_ { 1 };
};

using CreateEnvironmentFn = HRESULT (STDAPICALLTYPE *) (
    PCWSTR, PCWSTR, ICoreWebView2EnvironmentOptions *,
    ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *);

} // namespace ParlaWebView2
